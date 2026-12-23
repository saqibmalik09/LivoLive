import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

/// Backup-win return animation. The bundled SVGA fills `test-a` with the
/// returned coins and `test-b` with Lucky Reward.
class RoomBonusMultiplierSvgaOverlay extends StatefulWidget {
  final int multiplier;
  final int rewardCoins;
  final double stackOffsetY;
  /// Top of the area this animation may paint in. Used so it stays below
  /// a host YouTube player instead of covering it.
  final double minTop;
  /// Another backup win is waiting, so this one should leave quickly.
  final bool finishSoon;
  final VoidCallback onFinished;

  const RoomBonusMultiplierSvgaOverlay({
    super.key,
    required this.multiplier,
    required this.rewardCoins,
    this.stackOffsetY = 0,
    this.minTop = 0,
    this.finishSoon = false,
    required this.onFinished,
  });

  static const asset = 'assets/room/effects/luckky_reback.svga';

  @override
  State<RoomBonusMultiplierSvgaOverlay> createState() =>
      _RoomBonusMultiplierSvgaOverlayState();
}

class _RoomBonusMultiplierSvgaOverlayState
    extends State<RoomBonusMultiplierSvgaOverlay>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 4200);

  final GlobalKey<RaveSVGAPlayerState> _svgaKey =
      GlobalKey<RaveSVGAPlayerState>();
  late final AnimationController _controller;
  late final Animation<double> _fade;
  bool _finished = false;
  bool _started = false;
  Timer? _loadWatchdog;
  bool _hurrying = false;

  @override
  void initState() {
    super.initState();
    if (widget.finishSoon) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _hurryOut());
    }
    _controller = AnimationController(vsync: this, duration: _duration);
    _fade = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 12,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 70),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 18,
      ),
    ]).animate(_controller);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finishOnce();
    });
    _loadWatchdog = Timer(const Duration(seconds: 8), () {
      if (!mounted || _started) return;
      debugPrint('[LuckyReback] SVGA load timeout — dismissing');
      _finishOnce();
    });
  }

  void _onMovieLoaded(MovieEntity movie) {
    movie.dynamicItem.reset();
    movie.dynamicItem.setText(_slotText('${widget.rewardCoins}', 22), 'test-a');
    movie.dynamicItem.setText(_slotText('Lucky Reward', 16), 'test-b');
  }

  TextPainter _slotText(String text, double fontSize) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
          shadows: const [
            Shadow(color: Color(0xE6000000), offset: Offset(0, 1), blurRadius: 3),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void _onLoaded() {
    if (!mounted || _started) return;
    _loadWatchdog?.cancel();
    _started = true;
    setState(() {});
    _svgaKey.currentState?.syncDurationTo(_duration);
    _svgaKey.currentState?.play();
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(RoomBonusMultiplierSvgaOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.finishSoon && !oldWidget.finishSoon) _hurryOut();
  }

  void _hurryOut() {
    if (!mounted || _finished || _hurrying) return;
    _hurrying = true;
    _loadWatchdog?.cancel();
    if (!_started) {
      _finishOnce();
      return;
    }
    unawaited(
      _controller.animateTo(
        1,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeIn,
      ),
    );
  }

  void _finishOnce() {
    if (_finished) return;
    _finished = true;
    _loadWatchdog?.cancel();
    widget.onFinished();
  }

  @override
  void dispose() {
    _loadWatchdog?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final stripH = ((size.width * 0.94).clamp(300.0, 420.0)) / (720 / 220);
    final topGuard = widget.minTop.clamp(0.0, size.height * 0.55);
    final availH = (size.height - topGuard).clamp(160.0, size.height);
    final boxW = (size.width * 0.80).clamp(210.0, size.width);
    final boxH = (availH * 0.46).clamp(150.0, size.height * 0.34);
    final lift = stripH * 0.55 + 8;

    return Positioned(
      left: 0,
      right: 0,
      top: topGuard,
      bottom: 0,
      child: IgnorePointer(
        child: ClipRect(
          child: Opacity(
            opacity: _started ? 1 : 0,
            child: Align(
              alignment: Alignment.center,
              child: Transform.translate(
                offset: Offset(0, widget.stackOffsetY - lift),
                child: FadeTransition(
                  opacity: _fade,
                  child: SizedBox(
                    width: boxW,
                    height: boxH,
                    child: RaveSVGAPlayer(
                      key: _svgaKey,
                      resUrl: RoomBonusMultiplierSvgaOverlay.asset,
                      fit: BoxFit.contain,
                      repeat: false,
                      autoPlay: false,
                      onMovieLoaded: _onMovieLoaded,
                      onLoaded: _onLoaded,
                      onFinished: _finishOnce,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
