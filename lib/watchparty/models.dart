import 'dart:convert';

/// LiveKit data-channel topic used by the PickTV watch-party protocol v1.
const watchPartyTopic = 'picktv.watchparty.v1';

/// [MediaDescriptor.siteKey] used for PiliPlus on-demand (VOD) rooms.
///
/// The room server rejects unknown JSON fields, so the protocol schema cannot
/// grow a dedicated media-kind field. The kind is encoded in [siteKey] instead.
const watchPartyVideoSiteKey = 'piliplus.video';

/// [MediaDescriptor.siteKey] used for PiliPlus live rooms.
///
/// For live rooms [MediaDescriptor.vodId] carries the Bilibili room id.
const watchPartyLiveSiteKey = 'piliplus.live';

const roomCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ0123456789';
const roomCodeLength = 6;

String normalizeRoomCode(String value) => value.trim().toUpperCase();

bool isValidRoomCode(String value) {
  final normalized = normalizeRoomCode(value);
  return normalized.length == roomCodeLength &&
      normalized.codeUnits.every(
        (character) =>
            roomCodeAlphabet.contains(String.fromCharCode(character)),
      );
}

final class MediaDescriptor {
  const MediaDescriptor({
    required this.siteKey,
    required this.vodId,
    required this.vodName,
    this.vodPic = '',
    this.flag = '',
    this.episodeName = '',
    this.episodeIndex = 0,
  });

  /// Builds the descriptor for a PiliPlus on-demand video.
  ///
  /// [vodId] is the bvid, [flag] carries the cid and [episodeIndex] the page
  /// (分P) index so a guest can land on the exact part the host is playing.
  const MediaDescriptor.video({
    required String bvid,
    required String cid,
    required String title,
    String pic = '',
    String episodeName = '',
    int episodeIndex = 0,
  }) : this(
         siteKey: watchPartyVideoSiteKey,
         vodId: bvid,
         vodName: title,
         vodPic: pic,
         flag: cid,
         episodeName: episodeName,
         episodeIndex: episodeIndex,
       );

  /// Builds the descriptor for a PiliPlus live room.
  const MediaDescriptor.live({
    required String roomId,
    required String title,
    String pic = '',
  }) : this(
         siteKey: watchPartyLiveSiteKey,
         vodId: roomId,
         vodName: title,
         vodPic: pic,
       );

  final String siteKey;
  final String vodId;
  final String vodName;
  final String vodPic;
  final String flag;
  final String episodeName;
  final int episodeIndex;

  bool get isLive => siteKey == watchPartyLiveSiteKey;

  bool sameEpisode(MediaDescriptor other) =>
      siteKey == other.siteKey &&
      vodId == other.vodId &&
      flag == other.flag &&
      ((episodeName.isNotEmpty && episodeName == other.episodeName) ||
          episodeIndex == other.episodeIndex);

  factory MediaDescriptor.fromJson(Map<String, dynamic> json) =>
      MediaDescriptor(
        siteKey: '${json['siteKey'] ?? ''}',
        vodId: '${json['vodId'] ?? ''}',
        vodName: '${json['vodName'] ?? ''}',
        vodPic: '${json['vodPic'] ?? ''}',
        flag: '${json['flag'] ?? ''}',
        episodeName: '${json['episodeName'] ?? ''}',
        episodeIndex: _integer(json['episodeIndex']),
      );

  Map<String, dynamic> toJson() => {
    'siteKey': siteKey,
    'vodId': vodId,
    'vodName': vodName,
    'vodPic': vodPic,
    'flag': flag,
    'episodeName': episodeName,
    'episodeIndex': episodeIndex,
  };
}

final class PlaybackState {
  const PlaybackState({
    required this.media,
    this.positionMs = 0,
    this.durationMs = 0,
    this.playing = false,
    this.idle = false,
    this.speed = 1,
    this.updatedAt = 0,
  });

  final MediaDescriptor media;
  final int positionMs;
  final int durationMs;
  final bool playing;

  /// True when the host left the player without a selected media.
  final bool idle;
  final double speed;
  final int updatedAt;

  factory PlaybackState.fromJson(Map<String, dynamic> json) => PlaybackState(
    media: MediaDescriptor.fromJson(_map(json['media'])),
    positionMs: _integer(json['positionMs']),
    durationMs: _integer(json['durationMs']),
    playing: json['playing'] == true,
    idle: json['idle'] == true,
    speed: _number(json['speed'], fallback: 1),
    updatedAt: _integer(json['updatedAt']),
  );

  Map<String, dynamic> toJson() => {
    'media': media.toJson(),
    'positionMs': positionMs,
    'durationMs': durationMs,
    'playing': playing,
    'idle': idle,
    'speed': speed,
    'updatedAt': updatedAt,
  };
}

final class SourceBundle {
  const SourceBundle({
    this.version = 1,
    this.vodConfigUrl = '',
    this.liveConfigUrl = '',
  });

  final int version;
  final String vodConfigUrl;
  final String liveConfigUrl;

  bool get isEmpty => vodConfigUrl.isEmpty && liveConfigUrl.isEmpty;

  factory SourceBundle.fromJson(Map<String, dynamic> json) => SourceBundle(
    version: _integer(json['version'], fallback: 1),
    vodConfigUrl: '${json['vodConfigUrl'] ?? ''}',
    liveConfigUrl: '${json['liveConfigUrl'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    if (vodConfigUrl.isNotEmpty) 'vodConfigUrl': vodConfigUrl,
    if (liveConfigUrl.isNotEmpty) 'liveConfigUrl': liveConfigUrl,
  };
}

final class RoomState {
  const RoomState({
    required this.code,
    required this.hostId,
    required this.controllerId,
    required this.sequence,
    required this.mediaEpoch,
    required this.playback,
    this.sourceBundle,
    required this.createdAt,
    required this.expiresAt,
  });

  final String code;
  final String hostId;
  final String controllerId;
  final int sequence;
  final int mediaEpoch;
  final PlaybackState playback;
  final SourceBundle? sourceBundle;
  final int createdAt;
  final int expiresAt;

  factory RoomState.fromJson(Map<String, dynamic> json) => RoomState(
    code: '${json['code'] ?? ''}',
    hostId: '${json['hostId'] ?? ''}',
    controllerId: '${json['controllerId'] ?? ''}',
    sequence: _integer(json['sequence']),
    mediaEpoch: _integer(json['mediaEpoch']),
    playback: PlaybackState.fromJson(_map(json['playback'])),
    sourceBundle: json['sourceBundle'] is Map
        ? SourceBundle.fromJson(_map(json['sourceBundle']))
        : null,
    createdAt: _integer(json['createdAt']),
    expiresAt: _integer(json['expiresAt']),
  );
}

final class Participant {
  const Participant({
    required this.id,
    required this.nickname,
    required this.joinedAt,
    required this.active,
    required this.micBlocked,
    required this.canControl,
  });

  final String id;
  final String nickname;
  final int joinedAt;
  final bool active;
  final bool micBlocked;
  final bool canControl;

  factory Participant.fromJson(Map<String, dynamic> json) => Participant(
    id: '${json['id'] ?? ''}',
    nickname: '${json['nickname'] ?? ''}',
    joinedAt: _integer(json['joinedAt']),
    active: json['active'] == true,
    micBlocked: json['micBlocked'] == true,
    canControl: json['canControl'] == true,
  );
}

final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.participantId,
    required this.nickname,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String participantId;
  final String nickname;
  final String text;
  final int createdAt;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: '${json['id'] ?? ''}',
    participantId: '${json['participantId'] ?? ''}',
    nickname: '${json['nickname'] ?? ''}',
    text: '${json['text'] ?? ''}',
    createdAt: _integer(json['createdAt']),
  );
}

final class RoomSnapshot {
  const RoomSnapshot({
    required this.room,
    this.participants = const [],
    this.messages = const [],
  });

  final RoomState room;
  final List<Participant> participants;
  final List<ChatMessage> messages;

  factory RoomSnapshot.fromJson(Map<String, dynamic> json) => RoomSnapshot(
    room: RoomState.fromJson(_map(json['room'])),
    participants: _list(json['participants'])
        .map((item) => Participant.fromJson(_map(item)))
        .toList(growable: false),
    messages: _list(json['messages'])
        .map((item) => ChatMessage.fromJson(_map(item)))
        .toList(growable: false),
  );
}

final class SessionResponse {
  const SessionResponse({
    required this.roomCode,
    required this.participantId,
    required this.sessionToken,
    required this.livekitUrl,
    required this.livekitToken,
    required this.snapshot,
  });

  final String roomCode;
  final String participantId;
  final String sessionToken;
  final String livekitUrl;
  final String livekitToken;
  final RoomSnapshot snapshot;

  factory SessionResponse.fromJson(Map<String, dynamic> json) =>
      SessionResponse(
        roomCode: '${json['roomCode'] ?? ''}',
        participantId: '${json['participantId'] ?? ''}',
        sessionToken: '${json['sessionToken'] ?? ''}',
        livekitUrl: '${json['livekitUrl'] ?? ''}',
        livekitToken: '${json['livekitToken'] ?? ''}',
        snapshot: RoomSnapshot.fromJson(_map(json['snapshot'])),
      );
}

final class Envelope {
  const Envelope({
    required this.version,
    required this.type,
    required this.roomId,
    required this.mediaEpoch,
    required this.sequence,
    required this.serverTime,
    required this.senderId,
    this.payload,
  });

  final int version;
  final String type;
  final String roomId;
  final int mediaEpoch;
  final int sequence;
  final int serverTime;
  final String senderId;
  final Object? payload;

  factory Envelope.fromJson(Map<String, dynamic> json) => Envelope(
    version: _integer(json['version']),
    type: '${json['type'] ?? ''}',
    roomId: '${json['roomId'] ?? ''}',
    mediaEpoch: _integer(json['mediaEpoch']),
    sequence: _integer(json['sequence']),
    serverTime: _integer(json['serverTime']),
    senderId: '${json['senderId'] ?? ''}',
    payload: json['payload'],
  );

  factory Envelope.decode(List<int> bytes) =>
      Envelope.fromJson(_map(jsonDecode(utf8.decode(bytes))));
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Object?> _list(Object? value) => value is List ? value : const [];
int _integer(Object? value, {int fallback = 0}) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
double _number(Object? value, {double fallback = 0}) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? fallback;
