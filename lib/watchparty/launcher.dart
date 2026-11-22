import 'package:PiliPlus/watchparty/api.dart';
import 'package:PiliPlus/watchparty/invite.dart';
import 'package:PiliPlus/watchparty/service.dart';
import 'package:PiliPlus/watchparty/widgets/party_join_dialog.dart';
import 'package:PiliPlus/watchparty/widgets/party_room_dialog.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Entry point for the watch-together flow, shared by the video and live pages.
abstract final class WatchPartyLauncher {
  /// Invitation received from a deep link before the room dialog was opened.
  static PartyInvite? pendingInvite;

  /// Opens the room panel when joined, otherwise the create/join dialog.
  static Future<void> open(BuildContext context) async {
    final service = WatchPartyService.instance;
    if (service.joined) {
      await showPartyRoomDialog(context);
      return;
    }
    final request = await showPartyJoinDialog(
      context,
      invite: pendingInvite,
    );
    if (request == null) return;
    pendingInvite = null;
    try {
      if (request.create) {
        final playback = service.currentPlayback;
        if (playback == null) {
          throw StateError('当前页面没有可以一起看的内容');
        }
        await service.createRoom(
          server: request.server,
          nickname: request.nickname,
          media: playback.media,
          playback: playback,
          createKey: request.createKey,
          roomCode: request.roomCode,
        );
      } else {
        await service.joinRoom(
          server: request.server,
          nickname: request.nickname,
          roomCode: request.roomCode,
        );
      }
    } on WatchPartyException catch (error) {
      SmartDialog.showToast(error.message);
      return;
    } catch (error) {
      SmartDialog.showToast('$error');
      return;
    }
    if (!context.mounted) return;
    await showPartyRoomDialog(context);
  }

  /// Parses and handles an incoming deep link if it is a party invitation.
  static void handleUri(Uri uri) {
    final invite = parsePartyInvite(uri.toString());
    if (invite != null) handleInvite(invite);
  }

  /// Handles a piliplus party invitation (legacy picktv links are accepted too).
  static void handleInvite(PartyInvite invite) {
    pendingInvite = invite;
    final context = Get.context;
    final route = Get.currentRoute;
    if (context != null &&
        context.mounted &&
        (route == '/videoV' || route == '/liveRoom')) {
      open(context);
    } else {
      SmartDialog.showToast('收到一起看邀请，请在播放页面打开一起看');
    }
  }
}
