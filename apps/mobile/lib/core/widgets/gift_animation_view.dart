import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:sk_live/core/util/gift_media.dart';
import 'package:sk_live/core/util/gift_show_duration.dart';
import 'package:sk_live/core/widgets/gift_video_player.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

/// Plays a gift animation in whatever format it was uploaded as: SVGA,
/// video (MP4/MOV/WebM), animated image (GIF/WebP/APNG) or Lottie JSON.
///
/// [onLoaded] fires once the first frame can be drawn. [onFinished] fires at
/// the end of one pass when not repeating — or when the file fails, so a
/// caller waiting on it is never stuck. Animated images report no end of
/// their own, so a single pass of one lasts [GiftShowDuration.stillImageMs].
class GiftAnimationView extends StatelessWidget {
  const GiftAnimationView({
    super.key,
    required this.url,
    this.fit = BoxFit.contain,
    this.repeat = true,
    this.muted = true,
    this.playbackSpeed = 1.0,
    this.streamIfNotCached = false,
    this.filterQuality = FilterQuality.low,
    this.onLoaded,
    this.onFinished,
  });

  final String url;
  final BoxFit fit;
  final bool repeat;
  final bool muted;

  /// SVGA only.
  final double playbackSpeed;

  /// Video only: start playing from the network instead of waiting for the
  /// whole file on a first play.
  final bool streamIfNotCached;
  final FilterQuality filterQuality;
  final VoidCallback? onLoaded;
  final VoidCallback? onFinished;

  @override
  Widget build(BuildContext context) {
    switch (GiftMedia.kindOf(url)) {
      case GiftMediaKind.none:
        return const SizedBox.shrink();
      case GiftMediaKind.video:
        return GiftVideoPlayer(
          url: url,
          muted: muted,
          repeat: repeat,
          fit: fit,
          streamIfNotCached: streamIfNotCached,
          onLoaded: onLoaded,
          onFinished: onFinished,
        );
      case GiftMediaKind.svga:
        return RaveSVGAPlayer(
          resUrl: url,
          fit: fit,
          repeat: repeat,
          playbackSpeed: playbackSpeed,
          filterQuality: filterQuality,
          onLoaded: onLoaded,
          onFinished: onFinished,
        );
      case GiftMediaKind.image:
      case GiftMediaKind.lottie:
        return _FileAnimation(
          url: url,
          lottie: GiftMedia.kindOf(url) == GiftMediaKind.lottie,
          fit: fit,
          repeat: repeat,
          filterQuality: filterQuality,
          onLoaded: onLoaded,
          onFinished: onFinished,
        );
    }
  }
}

class _FileAnimation extends StatefulWidget {
  const _FileAnimation({
    required this.url,
    required this.lottie,
    required this.fit,
    required this.repeat,
    required this.filterQuality,
    this.onLoaded,
    this.onFinished,
  });

  final String url;
  final bool lottie;
  final BoxFit fit;
  final bool repeat;
  final FilterQuality filterQuality;
  final VoidCallback? onLoaded;
  final VoidCallback? onFinished;

  @override
  State<_FileAnimation> createState() => _FileAnimationState();
}

class _FileAnimationState extends State<_FileAnimation> {
  File? _file;
  bool _loadedReported = false;
  bool _finishedReported = false;
  Timer? _passTimer;

  @override
  void initState() {
    super.initState();
    _file = GiftMedia.readyFile(widget.url);
    if (_file == null) {
      GiftMedia.load(widget.url).then((_) {
        if (!mounted) return;
        final file = GiftMedia.readyFile(widget.url);
        if (file == null) {
          _finish();
        } else {
          setState(() => _file = file);
        }
      }, onError: (Object _) => _finish());
    }
  }

  @override
  void dispose() {
    _passTimer?.cancel();
    super.dispose();
  }

  void _loaded(Duration pass) {
    if (_loadedReported) return;
    _loadedReported = true;
    widget.onLoaded?.call();
    if (!widget.repeat) {
      _passTimer = Timer(pass, _finish);
    }
  }

  void _finish() {
    if (_finishedReported) return;
    _finishedReported = true;
    widget.onFinished?.call();
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return const SizedBox.shrink();
    if (widget.lottie) {
      return Lottie.file(
        file,
        fit: widget.fit,
        repeat: widget.repeat,
        filterQuality: widget.filterQuality,
        onLoaded: (composition) {
          GiftMedia.rememberLength(widget.url, composition.duration);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _loaded(composition.duration),
          );
        },
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
          return const SizedBox.shrink();
        },
      );
    }
    // GIF / WebP / APNG animate on their own; Flutter loops them.
    return Image.file(
      file,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, _) {
        if (frame != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _loaded(
              const Duration(milliseconds: GiftShowDuration.stillImageMs),
            ),
          );
        }
        return child;
      },
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
        return const SizedBox.shrink();
      },
    );
  }
}
