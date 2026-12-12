import 'package:flutter/material.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:sk_live/core/util/svga_cache.dart';

class RaveSVGAPlayer extends StatefulWidget {
  final String resUrl;
  final BoxFit fit;
  final bool repeat;
  final VoidCallback? onFinished;
  final VoidCallback? onLoaded;

  final ValueChanged<MovieEntity>? onMovieLoaded;
  final bool autoPlay;
  final double playbackSpeed;

  /// Scaling quality of the images inside the animation. Low is enough for
  /// small tiles; gifts stretched to the screen need medium to stay crisp.
  final FilterQuality filterQuality;

  /// Paint canvas size. When null, SVGA uses the movie viewBox size.
  final Size? preferredSize;

  const RaveSVGAPlayer({
    super.key,
    required this.resUrl,
    this.fit = BoxFit.contain,
    this.repeat = true,
    this.onFinished,
    this.onLoaded,
    this.onMovieLoaded,
    this.autoPlay = true,
    this.playbackSpeed = 1.0,
    this.filterQuality = FilterQuality.low,
    this.preferredSize,
  });

  @override
  State<RaveSVGAPlayer> createState() => RaveSVGAPlayerState();
}

class RaveSVGAPlayerState extends State<RaveSVGAPlayer>
    with SingleTickerProviderStateMixin {
  SVGAAnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _controller = SVGAAnimationController(vsync: this);
    _controller!.addStatusListener((status) {
      if (status == AnimationStatus.completed && !widget.repeat) {
        _controller!.stop();
        widget.onFinished?.call();
      }
    });
    _loadAnimation();
  }

  @override
  void didUpdateWidget(RaveSVGAPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resUrl != widget.resUrl ||
        oldWidget.playbackSpeed != widget.playbackSpeed) {
      _loadAnimation();
    }
  }

  void _applyPlaybackSpeed() {
    final speed = widget.playbackSpeed;
    if (_controller == null || speed <= 0 || speed == 1.0) return;
    final ms = _controller!.duration?.inMilliseconds ?? 0;
    if (ms <= 0) return;
    _controller!.duration = Duration(
      milliseconds: (ms / speed).round().clamp(1, 120000),
    );
  }

  int? _nativeDurationMs;

  void play() {
    final controller = _controller;
    if (controller == null || controller.videoItem == null) return;
    if (widget.repeat) {
      controller.repeat();
    } else {
      controller.forward(from: 0);
    }
  }

  void freeze() {
    _controller?.stop();
  }

  void syncDurationTo(Duration target) {
    final controller = _controller;
    if (controller == null || controller.videoItem == null) return;
    _nativeDurationMs ??= controller.duration?.inMilliseconds;
    controller.duration = target;
  }

  Future<void> _loadAnimation() async {
    try {
      final MovieEntity videoItem;
      if (widget.resUrl.startsWith('assets/')) {
        // Cached too: decoding a bundled asset is CPU-bound, and repeating it
        // on every play is what made the global-win banner miss its load
        // deadline and skip the animation.
        videoItem = await SvgaCache.loadAsset(widget.resUrl);
      } else {
        // Cached: decodeFromURL re-downloads and re-parses on every play, which
        // is why gift animations arrived late and sometimes not at all.
        videoItem = await SvgaCache.load(widget.resUrl);
      }
      if (mounted && _controller != null) {
        widget.onMovieLoaded?.call(videoItem);
        setState(() {
          _controller!.videoItem = videoItem;
          _nativeDurationMs = _controller!.duration?.inMilliseconds;
          _applyPlaybackSpeed();
          if (widget.autoPlay) {
            if (widget.repeat) {
              _controller!.repeat();
            } else {
              _controller!.forward();
            }
          }
        });
        widget.onLoaded?.call();
      }
    } catch (e) {
      debugPrint('Error loading SVGA: $e');
      if (mounted) {
        widget.onFinished?.call();
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = widget.preferredSize;
    if (_controller == null || _controller!.videoItem == null) {
      if (canvas != null) {
        return SizedBox(width: canvas.width, height: canvas.height);
      }
      return const SizedBox.shrink();
    }

    final image = SVGAImage(
      _controller!,
      fit: widget.fit,
      preferredSize: canvas,
      clearsAfterStop: true,
      filterQuality: widget.filterQuality,
    );

    if (canvas != null) {
      return SizedBox(
        width: canvas.width,
        height: canvas.height,
        child: RepaintBoundary(child: image),
      );
    }
    return RepaintBoundary(child: image);
  }
}
