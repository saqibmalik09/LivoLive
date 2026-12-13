import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Send-again button after a gift: pink Strike disc with a white drain ring.
/// Optional xN badge above for non-lucky gifts. No seconds label.
class RoomGiftComboButton extends StatefulWidget {
  const RoomGiftComboButton({
    super.key,
    required this.giftIcon,
    required this.count,
    required this.tick,
    required this.window,
    required this.onTap,
    this.onLongPress,
    this.showCount = true,
    this.strikeStyle = false,
  });

  final String giftIcon;
  final int count;
  final int tick;
  final Duration window;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Lucky tap strip already shows xN — hide the badge above this button.
  final bool showCount;

  /// Pink Strike disc (lucky combo).
  final bool strikeStyle;

  @override
  State<RoomGiftComboButton> createState() => _RoomGiftComboButtonState();
}

class _RoomGiftComboButtonState extends State<RoomGiftComboButton>
    with TickerProviderStateMixin {
  static const double _size = 78;

  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: widget.window,
  )..forward();

  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  late final Animation<double> _popScale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.12), weight: 35),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.12,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 65,
    ),
  ]).animate(_pop);

  @override
  void didUpdateWidget(RoomGiftComboButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.window != widget.window) {
      _ring.duration = widget.window;
    }
    if (oldWidget.tick != widget.tick) {
      _ring.forward(from: 0);
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    _pop.dispose();
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: ScaleTransition(
          scale: _popScale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showCount) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'x${widget.count}',
                    style: const TextStyle(
                      color: Color(0xFFFFD54F),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      height: 1.15,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              AnimatedBuilder(
                animation: _glow,
                builder: (context, child) {
                  final pulse = 0.28 + _glow.value * 0.18;
                  final centerPulse = 0.38 + _glow.value * 0.28;
                  return Container(
                    width: _size + 12,
                    height: _size + 12,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        // Softer outer / corner glow — still above + around.
                        BoxShadow(
                          color: const Color(0xFFFF2DAA).withValues(alpha: pulse),
                          blurRadius: 12 + _glow.value * 6,
                          spreadRadius: 0.5 + _glow.value * 1.5,
                        ),
                        BoxShadow(
                          color: const Color(0xFFFF69B4)
                              .withValues(alpha: 0.22 + _glow.value * 0.12),
                          blurRadius: 8,
                          spreadRadius: 0,
                          offset: const Offset(0, -2),
                        ),
                        BoxShadow(
                          color:
                              const Color(0xFFFF1493).withValues(alpha: 0.28),
                          blurRadius: 5,
                          spreadRadius: 0,
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Centre glow — same pink family as the border glow.
                        Container(
                          width: _size * 0.72,
                          height: _size * 0.72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Color.fromRGBO(
                                  255,
                                  180,
                                  220,
                                  0.5 + _glow.value * 0.2,
                                ),
                                Color.fromRGBO(255, 45, 170, centerPulse * 0.45),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.45, 1.0],
                            ),
                          ),
                        ),
                        child!,
                      ],
                    ),
                  );
                },
                child: SizedBox(
                  width: _size,
                  height: _size,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: _size - 10,
                        height: _size - 10,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: Alignment(-0.15, -0.3),
                            radius: 1.05,
                            colors: [
                              Color(0xFFFF9AD4),
                              Color(0xFFFF1493),
                              Color(0xFFC4006A),
                            ],
                          ),
                          border: Border.fromBorderSide(
                            BorderSide(
                              color: Color(0xFFFFB6D9),
                              width: 1.5,
                            ),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'Strike',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.2,
                            height: 1,
                            shadows: [
                              Shadow(
                                color: Color(0xFFFF69B4),
                                blurRadius: 8,
                              ),
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: CustomPaint(
                            painter: _ComboRingPainter(progress: _ring),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComboRingPainter extends CustomPainter {
  _ComboRingPainter({required this.progress}) : super(repaint: progress);

  final Animation<double> progress;

  static const double _stroke = 3.2;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      _stroke / 2,
      _stroke / 2,
      size.width - _stroke,
      size.height - _stroke,
    );
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);

    final remaining = 1 - progress.value;
    if (remaining <= 0) return;
    final soft = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * remaining, false, soft);
    final core = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _stroke * 0.75;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * remaining, false, core);
  }

  @override
  bool shouldRepaint(_ComboRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
