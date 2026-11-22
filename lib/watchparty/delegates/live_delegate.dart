import 'dart:async';

import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/service.dart';

/// Bridges a [LiveRoomController] to a watch-party room.
///
/// Live rooms have no seekable timeline: only the shared live room identity is
/// synchronized, while chat and voice are handled by the room panel.
final class LiveWatchPartyDelegate implements WatchPartyPlaybackDelegate {
  LiveWatchPartyDelegate(this.controller) {
    Future.microtask(_sendLoadIfMediaDiffers);
  }

  final LiveRoomController controller;
  final WatchPartyService _service = WatchPartyService.instance;
  bool _attached = true;

  void dispose() {
    _attached = false;
  }

  /// Announces the current live room when the page opens inside a room.
  void _sendLoadIfMediaDiffers() {
    if (!_attached || !_service.joined || !_service.canControl) return;
    final room = _service.room;
    if (room == null || isSameMedia(room.playback.media)) return;
    _service.sendPlayback('LOAD');
  }

  @override
  PlaybackState buildPlaybackState() => PlaybackState(
    media: MediaDescriptor.live(
      roomId: '${controller.roomId}',
      title: controller.title.value,
    ),
    playing: controller.plPlayerController.playerStatus.isPlaying,
    updatedAt: _service.serverNow,
  );

  @override
  bool isSameMedia(MediaDescriptor media) =>
      media.isLive && media.vodId == '${controller.roomId}';

  @override
  Future<void> applyRemotePlayback(RoomState room, int generation) async {
    if (!_attached) return;
    final media = room.playback.media;
    if (!media.isLive || isSameMedia(media)) return;
    final roomId = int.tryParse(media.vodId);
    if (roomId == null) return;
    PageUtils.toLiveRoom(roomId, off: true);
  }
}
