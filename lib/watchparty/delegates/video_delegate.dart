import 'dart:async';

import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/playback_coordinator.dart';
import 'package:PiliPlus/watchparty/service.dart';

/// Bridges an on-demand [VideoDetailController] to a watch-party room.
///
/// Local play/pause/speed/seek actions are forwarded as reliable commands and
/// remote room state is applied through the drift-corrected coordinator.
final class VideoWatchPartyDelegate implements WatchPartyPlaybackDelegate {
  VideoWatchPartyDelegate(this.controller) {
    controller.plPlayerController
      ..addSpeedListener(_onSpeed)
      ..addSeekListener(_onSeek);
    _cidSubscription = controller.cid.listen(_onCidChanged);
    Future.microtask(_sendLoadIfMediaDiffers);
  }

  final VideoDetailController controller;
  final WatchPartyService _service = WatchPartyService.instance;
  final PlaybackCoordinator _coordinator = const PlaybackCoordinator();
  bool _attached = true;
  bool _applying = false;
  int _settleUntilMs = 0;
  int _generation = 0;
  StreamSubscription<int>? _cidSubscription;

  bool get _suppress =>
      _applying ||
      _service.applyingRemote ||
      DateTime.now().millisecondsSinceEpoch < _settleUntilMs;

  bool get _canSend =>
      _attached && !_suppress && _service.joined && _service.canControl;

  void dispose() {
    _attached = false;
    _cidSubscription?.cancel();
    controller.plPlayerController
      ..removeSpeedListener(_onSpeed)
      ..removeSeekListener(_onSeek);
  }

  void _onCidChanged(int cid) {
    if (!_canSend) return;
    _service.sendPlayback('CHANGE_EPISODE');
  }

  /// Announces the current media when a player opens inside an existing room.
  void _sendLoadIfMediaDiffers() {
    if (!_attached || !_service.joined || !_service.canControl) return;
    final room = _service.room;
    if (room == null || isSameMedia(room.playback.media)) return;
    _service.sendPlayback('LOAD');
  }

  /// Called from the video page's existing [PlPlayerController] status listener.
  void onStatus(PlayerStatus status) {
    if (!_canSend) return;
    if (status == PlayerStatus.playing) {
      _service.sendPlayback('PLAY');
    } else if (status == PlayerStatus.paused) {
      _service.sendPlayback('PAUSE');
    }
  }

  void _onSpeed(double speed) {
    if (!_canSend) return;
    _service.sendPlayback('SET_SPEED');
  }

  void _onSeek(Duration position) {
    if (!_canSend) return;
    _service.sendPlayback('SEEK');
  }

  String get _title =>
      controller.isUgc ? controller.ugcIntroCtr.videoDetail.value.title ?? '' : '';

  String get _partName {
    if (!controller.isUgc) return '';
    final pages = controller.ugcIntroCtr.videoDetail.value.pages;
    if (pages == null) return '';
    for (final page in pages) {
      if (page.cid == controller.cid.value) return page.part ?? '';
    }
    return '';
  }

  int get _partIndex {
    if (!controller.isUgc) return 0;
    final pages = controller.ugcIntroCtr.videoDetail.value.pages;
    if (pages == null) return 0;
    for (var index = 0; index < pages.length; index++) {
      if (pages[index].cid == controller.cid.value) return index;
    }
    return 0;
  }

  @override
  PlaybackState buildPlaybackState() {
    final player = controller.plPlayerController;
    return PlaybackState(
      media: MediaDescriptor.video(
        bvid: controller.bvid,
        cid: '${controller.cid.value}',
        title: _title,
        pic: controller.cover.value,
        episodeName: _partName,
        episodeIndex: _partIndex,
      ),
      positionMs: player.positionInMilliseconds,
      durationMs: player.durationInMilliseconds,
      playing: player.playerStatus.isPlaying,
      speed: player.playbackSpeed,
      updatedAt: _service.serverNow,
    );
  }

  @override
  bool isSameMedia(MediaDescriptor media) {
    if (media.siteKey != watchPartyVideoSiteKey) return false;
    return media.vodId == controller.bvid &&
        media.flag == '${controller.cid.value}';
  }

  @override
  Future<void> applyRemotePlayback(RoomState room, int generation) async {
    if (!_attached) return;
    _generation = generation;
    _applying = true;
    try {
      final playback = room.playback;
      if (!isSameMedia(playback.media)) {
        final inPlace = await _loadMedia(playback.media);
        if (!inPlace || !_attached || generation != _generation) return;
      }
      final player = controller.plPlayerController;
      final correction = _coordinator.correction(
        state: playback,
        localPositionMs: player.positionInMilliseconds,
        serverNowMs: _service.serverNow,
      );
      final targetRate = correction.kind == CorrectionKind.rate
          ? correction.rate
          : playback.speed;
      if ((targetRate - player.playbackSpeed).abs() > 0.001) {
        await player.setPlaybackSpeed(targetRate);
      }
      if (correction.kind == CorrectionKind.seek) {
        await player.seekTo(Duration(milliseconds: correction.positionMs));
      }
      if (playback.playing && !player.playerStatus.isPlaying) {
        await player.play();
      } else if (!playback.playing && player.playerStatus.isPlaying) {
        await player.pause();
      }
    } finally {
      _applying = false;
      _settleUntilMs = DateTime.now().millisecondsSinceEpoch + 800;
    }
  }

  /// Returns true when the media can be applied on the current page.
  ///
  /// A different video or live room is opened through navigation instead, so
  /// the caller must not keep applying the old room state afterwards.
  Future<bool> _loadMedia(MediaDescriptor media) async {
    if (media.isLive) {
      final roomId = int.tryParse(media.vodId);
      if (roomId == null) throw StateError('直播房间号无效');
      PageUtils.toLiveRoom(roomId, off: true);
      return false;
    }
    if (media.siteKey != watchPartyVideoSiteKey) {
      throw StateError('不支持的媒体类型');
    }
    final cid = int.tryParse(media.flag);
    if (cid == null || cid <= 0) throw StateError('缺少视频分P信息');
    PageUtils.toVideoPage(
      bvid: media.vodId,
      cid: cid,
      off: true,
      title: media.vodName.isEmpty ? null : media.vodName,
      cover: media.vodPic.isEmpty ? null : media.vodPic,
    );
    return false;
  }
}
