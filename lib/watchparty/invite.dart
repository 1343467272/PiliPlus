import 'package:PiliPlus/watchparty/models.dart';

/// A validated invitation carried by the `piliplus://party` deep link.
///
/// The `picktv` scheme is also accepted so rooms can be shared across the two
/// clients.
final class PartyInvite {
  const PartyInvite({required this.server, required this.roomCode});

  final String server;
  final String roomCode;
}

const _partySchemes = {'piliplus', 'picktv'};

PartyInvite? parsePartyInvite(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !_partySchemes.contains(uri.scheme.toLowerCase()) ||
      uri.host.toLowerCase() != 'party') {
    return null;
  }
  final server = uri.queryParameters['server']?.trim() ?? '';
  final room = normalizeRoomCode(uri.queryParameters['room'] ?? '');
  if (!_isAllowedServer(server) || !isValidRoomCode(room)) return null;
  return PartyInvite(server: server, roomCode: room);
}

/// Builds the shareable invitation link for a room.
String buildPartyInvite({required String server, required String roomCode}) {
  return Uri(
    scheme: 'piliplus',
    host: 'party',
    queryParameters: {
      'server': server,
      'room': normalizeRoomCode(roomCode),
    },
  ).toString();
}

bool _isAllowedServer(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.host.isEmpty) {
    return false;
  }
  if (uri.scheme == 'https') return true;
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '::1') return true;
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((part) => part == null)) return false;
  final a = parts[0]!;
  final b = parts[1]!;
  return a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254);
}
