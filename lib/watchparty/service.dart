import 'dart:async';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/watchparty/api.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/session.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// Persisted watch-party settings backed by the shared Hive settings box.
abstract final class WatchPartyPrefs {
  static const _server = 'watchPartyServer';
  static const _nickname = 'watchPartyNickname';
  static const _shareSources = 'watchPartyShareSources';
  static const _createKey = 'watchPartyCreateKey';
  static const _deviceId = 'watchPartyDeviceId';
  static const _chatPopups = 'watchPartyChatPopups';

  static String get server =>
      (GStorage.setting.get(_server) as String?) ?? '';
  static set server(String value) {
    GStorage.setting.put(_server, value);
  }

  static String get nickname =>
      (GStorage.setting.get(_nickname) as String?) ?? '';
  static set nickname(String value) {
    GStorage.setting.put(_nickname, value);
  }

  static bool get shareSources =>
      (GStorage.setting.get(_shareSources) as bool?) ?? true;
  static set shareSources(bool value) {
    GStorage.setting.put(_shareSources, value);
  }

  static bool get chatPopups =>
      (GStorage.setting.get(_chatPopups) as bool?) ?? true;
  static set chatPopups(bool value) {
    GStorage.setting.put(_chatPopups, value);
  }

  static String get createKey =>
      (GStorage.setting.get(_createKey) as String?) ?? '';
  static set createKey(String value) {
    GStorage.setting.put(_createKey, value);
  }

  /// Stable per-install identifier used by the room server for reconnects.
  static String get deviceId {
    final existing = GStorage.setting.get(_deviceId) as String?;
    if (existing != null && existing.isNotEmpty) return existing;
    final value = const Uuid().v4();
    GStorage.setting.put(_deviceId, value);
    return value;
  }
}

/// Implemented by the active player page so the service can push remote state.
///
/// Only one delegate is active at a time (the page that owns the current
/// [PlPlayerController] instance).
abstract interface class WatchPartyPlaybackDelegate {
  /// Snapshots the local player for an outgoing playback command.
  PlaybackState buildPlaybackState();

  /// Whether the locally loaded media already matches [media].
  bool isSameMedia(MediaDescriptor media);

  /// Loads/switches media if needed and applies the authoritative state.
  Future<void> applyRemotePlayback(RoomState room, int generation);
}

/// Process-wide watch-party coordinator.
final class WatchPartyService extends ChangeNotifier {
  WatchPartyService._();

  static final WatchPartyService instance = WatchPartyService._();

  WatchPartySession? _session;
  WatchPartyPlaybackDelegate? _delegate;
  int _lastAppliedSequence = 0;
  int _remoteApplyGeneration = 0;
  Timer? _snapshotTimer;
  bool _applyingRemote = false;
  final StreamController<ChatMessage> _chatPopups =
      StreamController<ChatMessage>.broadcast();
  StreamSubscription<ChatMessage>? _popupSubscription;

  WatchPartySession? get session => _session;
  bool get joined => _session?.joined ?? false;
  bool get applyingRemote => _applyingRemote;
  bool get isHost => _session?.isHost ?? false;
  bool get canControl => _session?.canControl ?? true;
  bool get isActiveController => _session?.isActiveController ?? false;
  bool get microphoneEnabled => _session?.microphoneEnabled ?? false;
  List<String> get activeSpeakers => _session?.activeSpeakers ?? const [];
  String? get error => _session?.error;
  List<ChatMessage> get messages => _session?.messages ?? const [];

  /// Broadcast of chat messages from other participants, for popups.
  Stream<ChatMessage> get chatPopups => _chatPopups.stream;
  List<Participant> get participants =>
      _session?.snapshot?.participants ?? const [];
  RoomState? get room => _session?.snapshot?.room;
  String get roomCode => _session?.credentials?.roomCode ?? '';
  String get participantId => _session?.participantId ?? '';
  int get serverNow =>
      _session?.serverNow ?? DateTime.now().millisecondsSinceEpoch;

  /// Snapshot of the attached player, used to seed a newly created room.
  PlaybackState? get currentPlayback => _delegate?.buildPlaybackState();

  void attachDelegate(WatchPartyPlaybackDelegate delegate) {
    _delegate = delegate;
    // When a player page opens inside an existing room (for example after a
    // remote media change navigated to a new page), apply the current state.
    final session = _session;
    final room = session?.snapshot?.room;
    if (session != null &&
        room != null &&
        room.controllerId != session.participantId) {
      final generation = ++_remoteApplyGeneration;
      unawaited(_applyRemote(delegate, room, generation));
    }
  }

  void detachDelegate(WatchPartyPlaybackDelegate delegate) {
    if (identical(_delegate, delegate)) _delegate = null;
  }

  Future<void> createRoom({
    required String server,
    required String nickname,
    required MediaDescriptor media,
    required PlaybackState playback,
    String createKey = '',
    String roomCode = '',
    SourceBundle? sourceBundle,
  }) async {
    final api = WatchPartyApi(server);
    final response = await api.createRoom(
      nickname: nickname,
      deviceId: WatchPartyPrefs.deviceId,
      createKey: createKey,
      media: media,
      playback: playback,
      roomCode: roomCode,
      sourceBundle: sourceBundle,
    );
    await _install(api, response);
  }

  Future<void> joinRoom({
    required String server,
    required String nickname,
    required String roomCode,
  }) async {
    final api = WatchPartyApi(server);
    final response = await api.joinRoom(
      roomCode: roomCode,
      nickname: nickname,
      deviceId: WatchPartyPrefs.deviceId,
    );
    await _install(api, response);
  }

  Future<void> _install(WatchPartyApi api, SessionResponse response) async {
    await _teardown(notify: false);
    final session = WatchPartySession(api)..addListener(_onSessionChanged);
    _session = session;
    _lastAppliedSequence = 0;
    try {
      await session.connect(response);
    } catch (_) {
      session
        ..removeListener(_onSessionChanged)
        ..dispose();
      _session = null;
      notifyListeners();
      rethrow;
    }
    _popupSubscription = session.chatPopups.listen(_chatPopups.add);
    _snapshotTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final current = _session;
      final delegate = _delegate;
      if (current == null || delegate == null) return;
      if (!current.isActiveController) return;
      current
          .sendPlayback(
            'SNAPSHOT',
            delegate.buildPlaybackState(),
            periodic: true,
          )
          .ignore();
    });
    notifyListeners();
  }

  void _onSessionChanged() {
    final session = _session;
    final currentRoom = session?.snapshot?.room;
    if (session != null &&
        currentRoom != null &&
        currentRoom.sequence > _lastAppliedSequence &&
        currentRoom.controllerId != session.participantId) {
      _lastAppliedSequence = currentRoom.sequence;
      final delegate = _delegate;
      if (delegate != null) {
        final generation = ++_remoteApplyGeneration;
        unawaited(_applyRemote(delegate, currentRoom, generation));
      }
    }
    notifyListeners();
  }

  Future<void> _applyRemote(
    WatchPartyPlaybackDelegate delegate,
    RoomState room,
    int generation,
  ) async {
    _applyingRemote = true;
    try {
      await delegate.applyRemotePlayback(room, generation);
    } catch (_) {
      // The delegate surfaces its own user-facing error.
    } finally {
      if (generation == _remoteApplyGeneration) _applyingRemote = false;
    }
  }

  /// Sends a reliable playback command using the active delegate's state.
  Future<void> sendPlayback(String type, {bool force = false}) async {
    final session = _session;
    final delegate = _delegate;
    if (session == null || delegate == null) return;
    if (!force && !session.canControl) return;
    await session.sendPlayback(type, delegate.buildPlaybackState());
  }

  Future<void> sendChat(String text) async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.sendChat(text);
  }

  Future<void> requestPlaybackControl() async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.requestPlaybackControl();
    notifyListeners();
  }

  Future<void> grantPlaybackControl(String participantId, bool grant) async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.grantPlaybackControl(participantId, grant);
    notifyListeners();
  }

  Future<void> reclaimActiveController() async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.reclaimActiveController();
    notifyListeners();
  }

  Future<void> moderateParticipant(
    String action, {
    String? participantId,
  }) async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.moderateParticipant(action, participantId: participantId);
    notifyListeners();
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.setMicrophoneEnabled(enabled);
    notifyListeners();
  }

  /// Remote speaker gain for [participantId] (0.0 - [WatchPartySession.maxRemoteVolume]).
  double remoteVolume(String participantId) =>
      _session?.remoteVolume(participantId) ?? 1;

  Future<void> setRemoteVolume(String participantId, double volume) async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.setRemoteVolume(participantId, volume);
    notifyListeners();
  }

  Future<void> closeRoom() async {
    final session = _session;
    if (session == null) throw StateError('尚未加入房间');
    await session.closeRoom();
    await _teardown();
  }

  Future<void> disconnect() => _teardown();

  Future<void> _teardown({bool notify = true}) async {
    _snapshotTimer?.cancel();
    _snapshotTimer = null;
    final session = _session;
    _session = null;
    _lastAppliedSequence = 0;
    _remoteApplyGeneration++;
    _applyingRemote = false;
    await _popupSubscription?.cancel();
    _popupSubscription = null;
    if (session != null) {
      session.removeListener(_onSessionChanged);
      await session.disconnect();
      session.dispose();
    }
    if (notify) notifyListeners();
  }
}
