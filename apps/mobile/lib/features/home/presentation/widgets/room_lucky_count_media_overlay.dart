import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/gift_animation_view.dart';

/// Media when a lucky / lucky-pro combo hits a dashboard count.
/// Sits just above the tap-combo strip (same vertical band as the bonus bar).
class RoomLuckyCountMediaOverlay extends StatefulWidget {
  final String mediaUrl;
  final VoidCallback onFinished;

  const RoomLuckyCountMediaOverlay({
    super.key,
    required this.mediaUrl,
    required this.onFinished,
  });

  @override
  State<RoomLuckyCountMediaOverlay> createState() =>
      _RoomLuckyCountMediaOverlayState();
}

class _RoomLuckyCountMediaOverlayState extends State<RoomLuckyCountMediaOverlay>
    with SingleTickerProviderStateMixin {
  static const _hold = Duration(milliseconds: 2800);

  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  bool _finished = false;
  bool _started = false;
  Timer? _loadWatchdog;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _fade = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 10,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 72),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 18,
      ),
    ]).animate(_controller);
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.72,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 14,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 86),
    ]).animate(_controller);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finishOnce();
    });
    _loadWatchdog = Timer(const Duration(seconds: 4), () {
      if (!mounted || _started) return;
      _finishOnce();
    });
    if (MediaUrlUtil.isSvgUrl(widget.mediaUrl)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onLoaded());
    }
  }

  void _onLoaded() {
    if (!mounted || _started) return;
    _loadWatchdog?.cancel();
    _started = true;
    setState(() {});
    _controller.forward(from: 0);
    if (_looksStillImage(widget.mediaUrl)) {
      _holdTimer?.cancel();
      _holdTimer = Timer(_hold, _finishOnce);
    }
  }

  bool _looksStillImage(String url) {
    if (MediaUrlUtil.isSvgaUrl(url) || MediaUrlUtil.isVideoUrl(url)) {
      return false;
    }
    String path;
    try {
      path = Uri.parse(url.trim()).path.toLowerCase();
    } catch (_) {
      path = url.toLowerCase();
    }
    return path.endsWith('.png') ||
        path.endsWith('.jpg') ||
        path.endsWith('.jpeg') ||
        path.endsWith('.webp') ||
        path.endsWith('.gif') ||
        path.endsWith('.svg');
  }

  void _finishOnce() {
    if (_finished) return;
    _finished = true;
    _loadWatchdog?.cancel();
    _holdTimer?.cancel();
    widget.onFinished();
  }

  @override
  void dispose() {
    _loadWatchdog?.cancel();
    _holdTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final url = MediaUrlUtil.nullableMediaUrl(widget.mediaUrl) ?? widget.mediaUrl;

    // Match RoomBonusPattiOverlay bar geometry so this sits just above it.
    final barW = (size.width * 0.94).clamp(300.0, 420.0);
    const nativeAspect = 720 / 220;
    final barH = barW / nativeAspect;
    final stripTop = (size.height - barH) / 2;
    final boxH = (size.height * 0.22).clamp(140.0, 200.0);
    final boxW = size.width * 0.78;

    Widget media;
    if (MediaUrlUtil.isSvgUrl(url)) {
      media = SvgPicture.network(
        url,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    } else {
      media = GiftAnimationView(
        url: url,
        fit: BoxFit.contain,
        repeat: false,
        onLoaded: _onLoaded,
        onFinished: _finishOnce,
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      top: (stripTop - boxH * 0.92).clamp(MediaQuery.paddingOf(context).top, size.height),
      height: boxH,
      child: IgnorePointer(
        child: Opacity(
          opacity: _started ? 1 : 0,
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: _scale,
              child: Center(
                child: SizedBox(
                  width: boxW,
                  height: boxH,
                  child: media,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
