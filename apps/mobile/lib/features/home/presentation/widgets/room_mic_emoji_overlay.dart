import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

class RoomMicEmojiOverlayRequest {
  const RoomMicEmojiOverlayRequest({
    required this.seatIndex,
    required this.imageUrl,
    this.svgaUrl,
    this.dedupeKey,
    this.extraKeys = const [],
    this.echo = false,
    required this.resolveCenter,
  });

  final int seatIndex;
  final String imageUrl;
  final String? svgaUrl;
  final String? dedupeKey;
  final List<String> extraKeys;
  /// Gateway / postgres copies of a send that may already be on screen.
  final bool echo;
  final Offset Function(int seatIndex) resolveCenter;
}

class RoomMicEmojiOverlayController {
  RoomMicEmojiOverlayManagerState? _state;

  void _attach(RoomMicEmojiOverlayManagerState state) => _state = state;

  void _detach(RoomMicEmojiOverlayManagerState state) {
    if (_state == state) _state = null;
  }

  void play(RoomMicEmojiOverlayRequest request) => _state?.play(request);

  bool hasPlayed(String dedupeKey) => _state?.hasPlayed(dedupeKey) ?? false;

  void markPlayed(String dedupeKey) => _state?.markPlayed(dedupeKey);

  void clearAll() => _state?.clearAll();
}

class RoomMicEmojiOverlayManager extends StatefulWidget {
  const RoomMicEmojiOverlayManager({
    super.key,
    required this.controller,
    required this.child,
  });

  final RoomMicEmojiOverlayController controller;
  final Widget child;

  @override
  State<RoomMicEmojiOverlayManager> createState() =>
      RoomMicEmojiOverlayManagerState();
}

class RoomMicEmojiOverlayManagerState extends State<RoomMicEmojiOverlayManager>
    with TickerProviderStateMixin {
  final List<_ActiveOverlay> _active = [];
  final Set<String> _playedKeys = {};
  final Map<String, DateTime> _recentPrints = {};
  int _overlaySeq = 0;

  static const _echoWindow = Duration(milliseconds: 1800);
  static const _maxSeatResolveAttempts = 8;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
  }

  @override
  void dispose() {
    widget.controller._detach(this);
    for (final item in _active) {
      item.controller.dispose();
    }
    super.dispose();
  }

  bool hasPlayed(String dedupeKey) => _playedKeys.contains(dedupeKey);

  void markPlayed(String dedupeKey) {
    if (dedupeKey.isEmpty) return;
    _playedKeys.add(dedupeKey);
    if (_playedKeys.length > 200) {
      _playedKeys.remove(_playedKeys.first);
    }
  }

  void clearAll() {
    for (final item in _active) {
      item.controller.dispose();
    }
    _active.clear();
    if (mounted) setState(() {});
  }

  List<String> _keysOf(RoomMicEmojiOverlayRequest request) {
    final keys = <String>[];
    final primary = request.dedupeKey?.trim() ?? '';
    if (primary.isNotEmpty) keys.add(primary);
    for (final key in request.extraKeys) {
      final trimmed = key.trim();
      if (trimmed.isNotEmpty && !keys.contains(trimmed)) keys.add(trimmed);
    }
    return keys;
  }

  String _fingerprint(RoomMicEmojiOverlayRequest request) {
    final svga = request.svgaUrl?.trim() ?? '';
    return '${request.seatIndex}|${request.imageUrl.trim()}|$svga';
  }

  bool _seenRecently(String fingerprint) {
    final at = _recentPrints[fingerprint];
    if (at == null) return false;
    return DateTime.now().difference(at) < _echoWindow;
  }

  void _rememberPrint(String fingerprint) {
    final now = DateTime.now();
    _recentPrints[fingerprint] = now;
    _recentPrints.removeWhere(
      (_, at) => now.difference(at) >= _echoWindow,
    );
    if (_recentPrints.length > 40) {
      _recentPrints.remove(_recentPrints.keys.first);
    }
  }

  void play(RoomMicEmojiOverlayRequest request) {
    _schedulePlay(request, 0);
  }

  void _schedulePlay(RoomMicEmojiOverlayRequest request, int attempt) {
    final keys = _keysOf(request);
    if (keys.any(_playedKeys.contains)) return;

    final fingerprint = _fingerprint(request);
    // Echoes share the seat art of a play that already started. A fresh tap
    // must still run, including a retry after the seat was not laid out yet
    // and postgres already showed the same emoji.
    if ((request.echo || attempt > 0) && _seenRecently(fingerprint)) {
      for (final key in keys) {
        markPlayed(key);
      }
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (keys.any(_playedKeys.contains)) return;

      final center = request.resolveCenter(request.seatIndex);
      if (center == Offset.zero) {
        if (attempt < _maxSeatResolveAttempts) {
          _schedulePlay(request, attempt + 1);
        }
        return;
      }

      if ((request.echo || attempt > 0) && _seenRecently(fingerprint)) {
        for (final key in keys) {
          markPlayed(key);
        }
        return;
      }

      for (final key in keys) {
        markPlayed(key);
      }
      _rememberPrint(fingerprint);

      final controller = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1800),
      );

      // Stay centered on the seat — pop in / hold / fade. No upward float.
      final scale = TweenSequence<double>([
        TweenSequenceItem(
          tween: Tween(
            begin: 0.35,
            end: 1.05,
          ).chain(CurveTween(curve: Curves.easeOutBack)),
          weight: 30,
        ),
        TweenSequenceItem(tween: Tween(begin: 1.05, end: 1.0), weight: 15),
        TweenSequenceItem(tween: ConstantTween(1.0), weight: 35),
        TweenSequenceItem(
          tween: Tween(
            begin: 1.0,
            end: 0.85,
          ).chain(CurveTween(curve: Curves.easeIn)),
          weight: 20,
        ),
      ]).animate(controller);

      final opacity = TweenSequence<double>([
        TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 12),
        TweenSequenceItem(tween: ConstantTween(1.0), weight: 58),
        TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 30),
      ]).animate(controller);

      final overlay = _ActiveOverlay(
        id: ++_overlaySeq,
        center: center,
        imageUrl: request.imageUrl,
        svgaUrl: request.svgaUrl,
        controller: controller,
        scale: scale,
        opacity: opacity,
      );

      setState(() => _active.add(overlay));

      controller.forward().whenComplete(() {
        if (!mounted) return;
        overlay.controller.dispose();
        setState(() => _active.remove(overlay));
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        ..._active.map(
          (item) => _OverlayBubble(key: ValueKey(item.id), item: item),
        ),
      ],
    );
  }
}

class _ActiveOverlay {
  _ActiveOverlay({
    required this.id,
    required this.center,
    required this.imageUrl,
    required this.svgaUrl,
    required this.controller,
    required this.scale,
    required this.opacity,
  });

  final int id;
  final Offset center;
  final String imageUrl;
  final String? svgaUrl;
  final AnimationController controller;
  final Animation<double> scale;
  final Animation<double> opacity;
}

class _OverlayBubble extends StatelessWidget {
  const _OverlayBubble({super.key, required this.item});

  final _ActiveOverlay item;

  @override
  Widget build(BuildContext context) {
    const size = 64.0;
    final svga = item.svgaUrl?.trim() ?? '';
    final useSvga = svga.isNotEmpty && MediaUrlUtil.isSvgaUrl(svga);

    return AnimatedBuilder(
      animation: item.controller,
      builder: (context, child) {
        return Positioned(
          left: item.center.dx - size / 2,
          top: item.center.dy - size / 2,
          child: IgnorePointer(
            child: Opacity(
              opacity: item.opacity.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: item.scale.value,
                child: SizedBox(
                  width: size,
                  height: size,
                  child: useSvga
                      ? RaveSVGAPlayer(
                          key: ValueKey(svga),
                          resUrl: svga,
                          repeat: false,
                          fit: BoxFit.contain,
                        )
                      : CachedNetworkImage(
                          key: ValueKey(item.imageUrl),
                          imageUrl: item.imageUrl,
                          fit: BoxFit.contain,
                          errorWidget: (_, __, ___) =>
                              const Icon(Icons.emoji_emotions, size: 36),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
