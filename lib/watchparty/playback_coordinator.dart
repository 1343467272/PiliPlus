import 'package:PiliPlus/watchparty/models.dart';

enum CorrectionKind { none, rate, seek }

final class PlaybackCorrection {
  const PlaybackCorrection(this.kind, {this.positionMs = 0, this.rate = 1});

  final CorrectionKind kind;
  final int positionMs;
  final double rate;
}

/// Computes how far the local player drifted from the authoritative room state.
///
/// Live streams never seek backwards, so [PlaybackCoordinator.correction] is
/// only applied to on-demand rooms.
final class PlaybackCoordinator {
  const PlaybackCoordinator();

  PlaybackCorrection correction({
    required PlaybackState state,
    required int localPositionMs,
    required int serverNowMs,
  }) {
    var target = state.positionMs;
    if (state.playing) {
      target += ((serverNowMs - state.updatedAt).clamp(0, 30000) * state.speed)
          .round();
    }
    target = target.clamp(0, state.durationMs > 0 ? state.durationMs : 1 << 62);
    final drift = target - localPositionMs;
    final absolute = drift.abs();
    if (absolute < 300) return const PlaybackCorrection(CorrectionKind.none);
    if (!state.playing || absolute > 1500) {
      return PlaybackCorrection(
        CorrectionKind.seek,
        positionMs: target,
        rate: state.speed,
      );
    }
    final adjustment = drift > 0 ? 0.05 : -0.05;
    return PlaybackCorrection(
      CorrectionKind.rate,
      positionMs: target,
      rate: (state.speed + adjustment).clamp(0.25, 4.0),
    );
  }
}
