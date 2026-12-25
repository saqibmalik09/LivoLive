import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

/// Backup-win return animation. The bundled SVGA fills `test-a` with the
/// returned coins and `test-b` with Lucky Reward. The big center glyph is a
/// baked `0`/`10`; that art is hidden and replaced with the roll multiplier.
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
    // Amount under the big number stays the returned coins.
    movie.dynamicItem.setText(_slotText('${widget.rewardCoins}', 22), 'test-a');
    movie.dynamicItem.setText(_slotText('Lucky Reward', 22), 'test-b');
    // Static center digits baked into the SVGA (gold 0 / 10).
    movie.dynamicItem.setHidden(true, 'img_86');
    movie.dynamicItem.setHidden(true, 'img_11951');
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
    final pad = MediaQuery.paddingOf(context);
    // Same geometry as RoomBonusPattiOverlay so this plate sits above the strip.
    final stripW = (size.width * 0.94).clamp(300.0, 420.0);
    const nativeAspect = 720 / 220;
    final stripH = stripW / nativeAspect;
    final stripTop = (size.height - stripH) / 2 + widget.stackOffsetY;
    const gap = 8.0;
    final topGuard = (widget.minTop > 0 ? widget.minTop : pad.top)
        .clamp(0.0, size.height * 0.55);
    final maxBottom = (stripTop - gap).clamp(topGuard, size.height);
    final maxH = (maxBottom - topGuard).clamp(0.0, size.height);
    final maxW = (size.width - 16).clamp(0.0, size.width);
    // 20% then another 15% smaller than the original 80% / 46% plate.
    final minW = 143.0 > maxW ? maxW : 143.0;
    final boxW = (size.width * 0.544).clamp(minW, maxW);
    final maxWantedH = size.height * 0.231;
    final minWantedH = 102.0 > maxWantedH ? maxWantedH : 102.0;
    final wantedH = ((size.height - topGuard) * 0.313).clamp(
      minWantedH,
      maxWantedH,
    );
    final boxH = wantedH > maxH ? maxH : wantedH;
    final top = (maxBottom - boxH).clamp(topGuard, maxBottom);

    final multiplier = widget.multiplier < 1 ? 1 : widget.multiplier;

    return Positioned(
      left: ((size.width - boxW) / 2).clamp(0.0, size.width),
      top: top,
      width: boxW,
      height: boxH,
      child: IgnorePointer(
        child: ClipRect(
          child: Opacity(
            opacity: _started ? 1 : 0,
            child: FadeTransition(
              opacity: _fade,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final bw = constraints.maxWidth;
                  final bh = constraints.maxHeight;
                  const viewBox = 440.0;
                  final scale = math.min(bw / viewBox, bh / viewBox);
                  final dx = (bw - viewBox * scale) / 2;
                  final dy = (bh - viewBox * scale) / 2;
                  // Center band where the baked gold digits sat.
                  final labelW = 280 * scale;
                  final labelH = 100 * scale;
                  final labelLeft = dx + (viewBox * scale - labelW) / 2;
                  final labelTop = dy + 148 * scale;
                  final fontSize = (52 * scale).clamp(22.0, 56.0).toDouble();
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      RaveSVGAPlayer(
                        key: _svgaKey,
                        resUrl: RoomBonusMultiplierSvgaOverlay.asset,
                        fit: BoxFit.contain,
                        repeat: false,
                        autoPlay: false,
                        onMovieLoaded: _onMovieLoaded,
                        onLoaded: _onLoaded,
                        onFinished: _finishOnce,
                      ),
                      Positioned(
                        left: labelLeft,
                        top: labelTop,
                        width: labelW,
                        height: labelH,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'x$multiplier',
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: const Color(0xFFFFF4C4),
                                fontSize: fontSize,
                                fontWeight: FontWeight.w900,
                                height: 1,
                                shadows: const [
                                  Shadow(
                                    color: Color(0xCC000000),
                                    offset: Offset(0, 2),
                                    blurRadius: 4,
                                  ),
                                  Shadow(
                                    color: Color(0xAA8A4B00),
                                    offset: Offset(0, 1),
                                    blurRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
