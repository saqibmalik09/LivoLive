import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/gift_animation_view.dart';

/// Center media when a sender's Lucky / Lucky Pro backup-win count hits a
/// dashboard milestone.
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
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finishOnce();
    });
    // Cold SVGA download can exceed a few seconds; dismissing early hid the
    // milestone even after the file arrived.
    _loadWatchdog = Timer(const Duration(seconds: 20), () {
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

    // Lucky strip sits on the vertical center. Keep this milestone just above
    // that strip, fully inside the screen, so the art cannot spill off the
    // edges the way the old win blast did.
    final stripH = ((size.width * 0.94).clamp(300.0, 420.0)) / (720 / 220);
    final boxW = (size.width * 0.92).clamp(240.0, size.width);
    final boxH = (size.height * 0.42).clamp(220.0, size.height * 0.48);
    final lift = stripH * 0.55 + 8;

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

    return Positioned.fill(
      child: IgnorePointer(
        child: ClipRect(
          child: Align(
            alignment: Alignment.center,
            child: Transform.translate(
              offset: Offset(0, -lift),
              child: SizedBox(
                width: boxW,
                height: boxH,
                child: media,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
