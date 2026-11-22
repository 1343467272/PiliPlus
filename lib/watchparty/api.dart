import 'package:dio/dio.dart';
import 'package:PiliPlus/watchparty/idn.dart';
import 'package:PiliPlus/watchparty/models.dart';

final class WatchPartyException implements Exception {
  const WatchPartyException(this.code, this.message, {this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

final class WatchPartyApi {
  WatchPartyApi(String server, {Dio? dio})
    : server = _normalizeServer(server),
      dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ),
          );

  final String server;
  final Dio dio;

  static String _normalizeServer(String input) {
    final value = input.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException('服务器地址必须是 HTTP 或 HTTPS 地址');
    }
    if (uri.scheme == 'http' && !_privateHost(uri.host)) {
      throw const FormatException('公网服务器必须使用 HTTPS');
    }
    return normalizeUrlHost(value);
  }

  static bool _privateHost(String host) {
    if (host == 'localhost' || host == '::1') return true;
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((value) => value == null)) return false;
    final a = parts[0]!;
    final b = parts[1]!;
    return a == 10 ||
        a == 127 ||
        (a == 192 && b == 168) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 169 && b == 254);
  }

  Future<int> serverTime() async {
    final response = await _request<Map<String, dynamic>>('GET', '/v1/time');
    return (response['serverTime'] as num?)?.toInt() ?? 0;
  }

  Future<SessionResponse> createRoom({
    required String nickname,
    required String deviceId,
    required String createKey,
    required MediaDescriptor media,
    required PlaybackState playback,
    String roomCode = '',
    SourceBundle? sourceBundle,
  }) async {
    final body = <String, dynamic>{
      'nickname': nickname,
      'deviceID': deviceId,
      'createKey': createKey,
      'media': media.toJson(),
      'playback': playback.toJson(),
      if (roomCode.trim().isNotEmpty) 'roomCode': normalizeRoomCode(roomCode),
      if (sourceBundle != null && !sourceBundle.isEmpty)
        'sourceBundle': sourceBundle.toJson(),
    };
    final response = await _request<Map<String, dynamic>>(
      'POST',
      '/v1/rooms',
      data: body,
    );
    return SessionResponse.fromJson(response);
  }

  Future<SessionResponse> joinRoom({
    required String roomCode,
    required String nickname,
    required String deviceId,
  }) async {
    final code = normalizeRoomCode(roomCode);
    if (!isValidRoomCode(code)) throw const FormatException('房间码格式不正确');
    final response = await _request<Map<String, dynamic>>(
      'POST',
      '/v1/rooms/$code/join',
      data: {'nickname': nickname, 'deviceID': deviceId},
    );
    return SessionResponse.fromJson(response);
  }

  Future<RoomSnapshot> snapshot(String code, String token) async =>
      RoomSnapshot.fromJson(
        await _request<Map<String, dynamic>>(
          'GET',
          '/v1/rooms/${normalizeRoomCode(code)}',
          token: token,
        ),
      );

  Future<Envelope> playback(
    String code,
    String token,
    String type,
    PlaybackState state, {
    bool snapshot = false,
  }) async => Envelope.fromJson(
    await _request<Map<String, dynamic>>(
      'POST',
      '/v1/rooms/${normalizeRoomCode(code)}/${snapshot ? 'snapshot' : 'playback'}',
      token: token,
      data: {'type': type, 'state': state.toJson()},
    ),
  );

  Future<ChatMessage> chat(String code, String token, String text) async =>
      ChatMessage.fromJson(
        await _request<Map<String, dynamic>>(
          'POST',
          '/v1/rooms/${normalizeRoomCode(code)}/chat',
          token: token,
          data: {'text': text},
        ),
      );

  Future<void> heartbeat(String code, String token) => _requestNoContent(
    'POST',
    '/v1/rooms/${normalizeRoomCode(code)}/heartbeat',
    token: token,
    data: const {},
  );

  Future<void> leave(String code, String token) => _requestNoContent(
    'POST',
    '/v1/rooms/${normalizeRoomCode(code)}/leave',
    token: token,
    data: const {},
  );

  Future<void> grantControl(
    String code,
    String token,
    String participantId,
    bool grant,
  ) => _requestNoContent(
    grant ? 'PUT' : 'DELETE',
    '/v1/rooms/${normalizeRoomCode(code)}/controllers/${Uri.encodeComponent(participantId)}',
    token: token,
    data: grant ? const {} : null,
  );

  Future<void> requestControl(String code, String token) => _requestNoContent(
    'POST',
    '/v1/rooms/${normalizeRoomCode(code)}/controller/request',
    token: token,
    data: const {},
  );

  Future<void> activateController(
    String code,
    String token,
    String participantId,
  ) async {
    await _request<Object?>(
      'POST',
      '/v1/rooms/${normalizeRoomCode(code)}/controller',
      token: token,
      data: {'participantId': participantId},
    );
  }

  Future<void> moderate(
    String code,
    String token,
    String action, {
    String? participantId,
  }) => _requestNoContent(
    'POST',
    '/v1/rooms/${normalizeRoomCode(code)}/moderation',
    token: token,
    data: {'action': action, 'participantId': ?participantId},
  );

  Future<void> updateSources(
    String code,
    String token,
    SourceBundle? bundle,
  ) => _requestNoContent(
    'PUT',
    '/v1/rooms/${normalizeRoomCode(code)}/sources',
    token: token,
    data: bundle?.toJson(),
  );

  Future<void> closeRoom(String code, String token) => _requestNoContent(
    'DELETE',
    '/v1/rooms/${normalizeRoomCode(code)}',
    token: token,
  );

  Future<T> _request<T>(
    String method,
    String path, {
    Object? data,
    String? token,
  }) async {
    try {
      final response = await dio.request<Object?>(
        '$server$path',
        data: data,
        options: Options(
          method: method,
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
          responseType: ResponseType.json,
        ),
      );
      return response.data as T;
    } on DioException catch (error) {
      final body = error.response?.data;
      final root = body is Map ? body['error'] : null;
      final message = root is Map ? '${root['message'] ?? ''}' : '';
      final code = root is Map
          ? '${root['code'] ?? 'http_error'}'
          : 'http_error';
      throw WatchPartyException(
        code,
        message.isNotEmpty
            ? message
            : 'HTTP ${error.response?.statusCode ?? 0}: ${_limited(body)}',
        statusCode: error.response?.statusCode,
      );
    }
  }

  Future<void> _requestNoContent(
    String method,
    String path, {
    Object? data,
    String? token,
  }) async {
    await _request<Object?>(method, path, data: data, token: token);
  }

  String _limited(Object? value) {
    final text = '$value';
    return text.length <= 300 ? text : '${text.substring(0, 300)}...';
  }
}
