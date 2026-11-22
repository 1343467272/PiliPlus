// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:PiliPlus/watchparty/api.dart';
import 'package:PiliPlus/watchparty/idn.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as livekit;

/// Owns a single watch-party room connection: REST credentials, LiveKit data
/// channel (room events) and the optional voice track.
final class WatchPartySession extends ChangeNotifier {
  WatchPartySession(this.api);

  final WatchPartyApi api;
  final List<ChatMessage> _messages = [];
  final Set<String> _messageIds = {};
  final StreamController<ChatMessage> _chatPopups =
      StreamController.broadcast();
  livekit.Room? _liveKitRoom;
  livekit.EventsListener<livekit.RoomEvent>? _listener;
  Timer? _heartbeat;
  Timer? _refresh;
  SessionResponse? credentials;
  RoomSnapshot? snapshot;
  String? error;
  bool connecting = false;
  bool microphoneEnabled = false;
  List<String> activeSpeakers = const [];
  int serverOffsetMs = 0;
  static const double maxRemoteVolume = 2;
  final Map<String, double> _remoteVolumes = {};
  static bool _liveKitInitialized = false;

  Stream<ChatMessage> get chatPopups => _chatPopups.stream;
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  String get participantId => credentials?.participantId ?? '';
  bool get joined => credentials != null;
  bool get isHost => snapshot?.room.hostId == participantId;
  bool get isActiveController => snapshot?.room.controllerId == participantId;
  bool get canControl =>
      isHost ||
      (snapshot?.participants.any(
            (item) => item.id == participantId && item.canControl,
          ) ??
          false);
  int get serverNow => DateTime.now().millisecondsSinceEpoch + serverOffsetMs;

  /// Aligns the platform audio session with media playback (PickTV's
  /// `MediaAudioType`): Android stays in `MODE_NORMAL`/`USAGE_MEDIA` so the
  /// volume keys keep controlling media volume and movie audio is not
  /// rerouted, while Apple keeps the communication category so the microphone
  /// still records. Must run before WebRTC initializes, hence before the room.
  static Future<void> _ensureLiveKitInitialized() async {
    if (_liveKitInitialized) return;
    _liveKitInitialized = true;
    try {
      await livekit.LiveKitClient.initialize(
        initialAudioSessionOptions:
            const livekit.AudioSessionOptions.communication(
              android: livekit.AndroidAudioSessionConfiguration.media,
            ),
      );
    } catch (_) {
      // Best-effort: fall back to LiveKit's default audio session policy.
    }
  }

  Future<void> connect(SessionResponse response) async {
    connecting = true;
    error = null;
    notifyListeners();
    try {
      await _ensureLiveKitInitialized();
      await _disconnectLiveKit();
      credentials = response;
      _replaceSnapshot(response.snapshot, historical: true);
      await _calibrateTime();
      final room = livekit.Room(
        roomOptions: const livekit.RoomOptions(
          adaptiveStream: true,
          dynacast: true,
        ),
      );
      _liveKitRoom = room;
      _listener = room.createListener()
        ..on<livekit.DataReceivedEvent>(_onData)
        ..on<livekit.TrackSubscribedEvent>((event) {
          if (event.track is livekit.RemoteAudioTrack) {
            _applyRemoteVolume(event.participant.identity);
          }
        })
        ..on<livekit.ActiveSpeakersChangedEvent>((event) {
          activeSpeakers = event.speakers
              .map((item) => item.identity)
              .toList(growable: false);
          notifyListeners();
        })
        ..on<livekit.RoomDisconnectedEvent>((event) {
          error = '语音和实时事件连接已断开';
          notifyListeners();
        });
      await room.connect(
        normalizeUrlHost(response.livekitUrl),
        response.livekitToken,
      );
      _heartbeat = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _sendHeartbeat(),
      );
      _refresh = Timer.periodic(
        const Duration(seconds: 20),
        (_) => refreshSnapshot(),
      );
    } catch (exception) {
      error = '$exception';
      rethrow;
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  Future<void> _calibrateTime() async {
    final started = DateTime.now().millisecondsSinceEpoch;
    final remote = await api.serverTime();
    final ended = DateTime.now().millisecondsSinceEpoch;
    serverOffsetMs = remote - ((started + ended) ~/ 2);
  }

  void _onData(livekit.DataReceivedEvent event) {
    if (event.topic != watchPartyTopic || credentials == null) return;
    try {
      final envelope = Envelope.decode(event.data);
      if (envelope.version != 1 || envelope.roomId != credentials!.roomCode) {
        return;
      }
      switch (envelope.type) {
        case 'CHAT':
          final message = ChatMessage.fromJson(
            Map<String, dynamic>.from(envelope.payload as Map),
          );
          if (_messageIds.add(message.id)) {
            _messages.add(message);
            if (message.participantId != participantId) {
              _chatPopups.add(message);
            }
            notifyListeners();
          }
        case 'PLAY':
        case 'PAUSE':
        case 'SEEK':
        case 'SET_SPEED':
        case 'LOAD':
        case 'CHANGE_EPISODE':
        case 'SNAPSHOT':
          final current = snapshot;
          if (current == null || envelope.sequence < current.room.sequence) {
            return;
          }
          final playback = PlaybackState.fromJson(
            Map<String, dynamic>.from(envelope.payload as Map),
          );
          snapshot = RoomSnapshot(
            room: RoomState(
              code: current.room.code,
              hostId: current.room.hostId,
              controllerId: envelope.senderId.isEmpty
                  ? current.room.controllerId
                  : envelope.senderId,
              sequence: envelope.sequence,
              mediaEpoch: envelope.mediaEpoch,
              playback: playback,
              sourceBundle: current.room.sourceBundle,
              createdAt: current.room.createdAt,
              expiresAt: current.room.expiresAt,
            ),
            participants: current.participants,
            messages: _messages,
          );
          notifyListeners();
        case 'PARTICIPANTS':
        case 'AUTHORITY':
        case 'SOURCE_BUNDLE':
          unawaited(refreshSnapshot());
        case 'ROOM_CLOSED':
          final reason = envelope.payload is Map
              ? '${(envelope.payload as Map)['reason'] ?? ''}'
              : '';
          error = reason == 'playback_idle'
              ? '房间已连续 30 分钟未播放，已自动关闭'
              : '房间已关闭';
          unawaited(disconnect(sendLeave: false, preserveError: true));
      }
    } catch (_) {
      // A malformed data packet must not tear down the room connection.
    }
  }

  void _replaceSnapshot(RoomSnapshot value, {bool historical = false}) {
    snapshot = value;
    for (final message in value.messages) {
      if (_messageIds.add(message.id)) _messages.add(message);
    }
    if (!historical) notifyListeners();
  }

  Future<void> refreshSnapshot() async {
    final session = credentials;
    if (session == null) return;
    try {
      _replaceSnapshot(
        await api.snapshot(session.roomCode, session.sessionToken),
      );
    } on WatchPartyException catch (exception) {
      if (exception.statusCode == 401) error = '房间会话已过期，请重新加入';
      notifyListeners();
    }
  }

  Future<void> _sendHeartbeat() async {
    final session = credentials;
    if (session == null) return;
    try {
      await api.heartbeat(session.roomCode, session.sessionToken);
    } catch (_) {}
  }

  Future<Envelope> sendPlayback(
    String type,
    PlaybackState state, {
    bool periodic = false,
  }) async {
    final session = credentials;
    if (session == null) throw StateError('尚未加入房间');
    if (periodic && !isActiveController) {
      throw StateError('只有当前同步设备可以发送进度快照');
    }
    if (!periodic && !canControl) throw StateError('没有播放控制权限');
    try {
      final result = await api.playback(
        session.roomCode,
        session.sessionToken,
        type,
        state,
        snapshot: periodic,
      );
      if (!periodic) await refreshSnapshot();
      return result;
    } on WatchPartyException catch (exception) {
      if (exception.statusCode == 403) await refreshSnapshot();
      rethrow;
    }
  }

  Future<void> sendChat(String text) async {
    final session = credentials;
    final value = text.trim();
    if (session == null) throw StateError('尚未加入房间');
    if (value.isEmpty || value.runes.length > 500) {
      throw const FormatException('消息须为 1 到 500 字');
    }
    final message = await api.chat(
      session.roomCode,
      session.sessionToken,
      value,
    );
    if (_messageIds.add(message.id)) _messages.add(message);
    notifyListeners();
  }

  Future<void> requestPlaybackControl() async {
    final session = credentials;
    if (session == null) throw StateError('尚未加入房间');
    await api.requestControl(session.roomCode, session.sessionToken);
  }

  Future<void> grantPlaybackControl(String participantId, bool grant) async {
    final session = credentials;
    if (session == null || !isHost) throw StateError('只有房主可以修改控制权限');
    await api.grantControl(
      session.roomCode,
      session.sessionToken,
      participantId,
      grant,
    );
    await refreshSnapshot();
  }

  Future<void> reclaimActiveController() async {
    final session = credentials;
    if (session == null || !isHost) throw StateError('只有房主可以收回同步');
    await api.activateController(
      session.roomCode,
      session.sessionToken,
      participantId,
    );
    await refreshSnapshot();
  }

  Future<void> moderateParticipant(
    String action, {
    String? participantId,
  }) async {
    final session = credentials;
    if (session == null || !isHost) throw StateError('只有房主可以管理成员');
    await api.moderate(
      session.roomCode,
      session.sessionToken,
      action,
      participantId: participantId,
    );
    await refreshSnapshot();
  }

  Future<void> closeRoom() async {
    final session = credentials;
    if (session == null || !isHost) throw StateError('只有房主可以结束房间');
    await api.closeRoom(session.roomCode, session.sessionToken);
    await disconnect(sendLeave: false);
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    final room = _liveKitRoom;
    if (room == null) throw StateError('语音尚未连接');
    await room.localParticipant?.setMicrophoneEnabled(enabled);
    microphoneEnabled = enabled;
    notifyListeners();
  }

  /// Per-speaker software gain (0.0 - [maxRemoteVolume]); 1.0 is unity.
  double remoteVolume(String participantId) =>
      _remoteVolumes[participantId] ?? 1;

  Future<void> setRemoteVolume(String participantId, double volume) async {
    _remoteVolumes[participantId] = volume.clamp(0.0, maxRemoteVolume);
    await _applyRemoteVolume(participantId);
    notifyListeners();
  }

  Future<void> _applyRemoteVolume(String participantId) async {
    final room = _liveKitRoom;
    if (room == null) return;
    final participant = room.remoteParticipants[participantId];
    if (participant == null) return;
    final volume = remoteVolume(participantId);
    for (final publication in participant.audioTrackPublications) {
      final track = publication.track;
      if (track == null) continue;
      try {
        await rtc.Helper.setVolume(volume, track.mediaStreamTrack);
      } catch (_) {
        // Best-effort: platforms without per-track gain keep unity volume.
      }
    }
  }

  Future<void> disconnect({
    bool sendLeave = true,
    bool preserveError = false,
  }) async {
    final session = credentials;
    _heartbeat?.cancel();
    _refresh?.cancel();
    _heartbeat = null;
    _refresh = null;
    if (sendLeave && session != null) {
      try {
        await api.leave(session.roomCode, session.sessionToken);
      } catch (_) {}
    }
    await _disconnectLiveKit();
    credentials = null;
    snapshot = null;
    microphoneEnabled = false;
    activeSpeakers = const [];
    _remoteVolumes.clear();
    _messages.clear();
    _messageIds.clear();
    if (!preserveError) error = null;
    notifyListeners();
  }

  Future<void> _disconnectLiveKit() async {
    await _listener?.dispose();
    _listener = null;
    await _liveKitRoom?.disconnect();
    await _liveKitRoom?.dispose();
    _liveKitRoom = null;
  }

  @override
  void dispose() {
    unawaited(disconnect(sendLeave: false));
    _chatPopups.close();
    super.dispose();
  }
}
