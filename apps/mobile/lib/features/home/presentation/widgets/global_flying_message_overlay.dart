import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/active_room_provider.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/patti_room_navigator.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

class GlobalFlyingMessageOverlay extends ConsumerStatefulWidget {
  const GlobalFlyingMessageOverlay({
    super.key,
    required this.content,
    required this.onFinished,
    required this.onOff,
    this.avatarUrl,
    this.roomId,
    this.imageUrl,
    this.svgaUrl,
  });

  final String content;
  final String? avatarUrl;
  final String? roomId;
  final String? imageUrl;
  final String? svgaUrl;
  final VoidCallback onFinished;
  final VoidCallback onOff;

  @override
  ConsumerState<GlobalFlyingMessageOverlay> createState() =>
      _GlobalFlyingMessageOverlayState();
}

class _GlobalFlyingMessageOverlayState
    extends ConsumerState<GlobalFlyingMessageOverlay>
    with SingleTickerProviderStateMixin {
  // Slide in, stay readable at the top for 10s, then slide out.
  static const _displayDuration = Duration(milliseconds: 11800);
  static const _pauseWeight = 400.0;
  static const _enterWeight = 700.0;
  static const _holdWeight = 10000.0;
  static const _exitWeight = 700.0;

  late final AnimationController _controller;
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;
  bool _finished = false;
  bool _mediaReady = false;
  bool _playbackStarted = false;
  bool _svgaFailed = false;

  bool get _playSvga {
    final svga = widget.svgaUrl?.trim() ?? '';
    return !_svgaFailed && svga.isNotEmpty && MediaUrlUtil.isSvgaUrl(svga);
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _displayDuration);
    _slideAnimation = TweenSequence<Offset>([
      TweenSequenceItem(
        tween: ConstantTween<Offset>(const Offset(1.0, 0.0)),
        weight: _pauseWeight,
      ),
      TweenSequenceItem(
        tween: Tween<Offset>(
          begin: const Offset(1.0, 0.0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: _enterWeight,
      ),
      TweenSequenceItem(
        tween: ConstantTween<Offset>(Offset.zero),
        weight: _holdWeight,
      ),
      TweenSequenceItem(
        tween: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-1.5, 0.0),
        ).chain(CurveTween(curve: Curves.easeInCubic)),
        weight: _exitWeight,
      ),
    ]).animate(_controller);

    _fadeAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: ConstantTween<double>(0.0),
        weight: _pauseWeight,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: _enterWeight,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: _holdWeight),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeInCubic)),
        weight: _exitWeight,
      ),
    ]).animate(_controller);

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finishOnce();
    });

    if (!_playSvga) {
      _mediaReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _startPlayback());
    } else {
      Future<void>.delayed(const Duration(seconds: 8), () {
        if (!mounted || _finished || _playbackStarted) return;
        setState(() {
          _svgaFailed = true;
          _mediaReady = true;
        });
        _startPlayback();
      });
    }
  }

  void _onSvgaLoaded() {
    if (!mounted || _mediaReady) return;
    setState(() => _mediaReady = true);
    _startPlayback();
  }

  void _startPlayback() {
    if (_playbackStarted || !mounted) return;
    _playbackStarted = true;
    _controller.forward(from: 0);
  }

  void _finishOnce() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 8;
    final width = MediaQuery.sizeOf(context).width;
    final height = (width * 238 / 750).clamp(92.0, 132.0);
    final roomId = widget.roomId;
    final canOpen = roomId != null && roomId.trim().isNotEmpty;
    final liveRoomId = ref.watch(currentLiveRoomIdProvider);
    final allowTap =
        canOpen &&
        (liveRoomId == null || liveRoomId.toString() != roomId.toString());
    final imageUrl = widget.imageUrl?.trim() ?? '';

    final banner = Opacity(
      opacity: _mediaReady ? 1 : 0,
      child: SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_playSvga)
                RaveSVGAPlayer(
                  resUrl: widget.svgaUrl!,
                  fit: BoxFit.contain,
                  repeat: true,
                  autoPlay: true,
                  onLoaded: _onSvgaLoaded,
                )
              else if (imageUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.contain,
                  fadeInDuration: Duration.zero,
                  errorWidget: (_, _, _) => const _FallbackBanner(),
                )
              else
                const _FallbackBanner(),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  width * 0.07,
                  10,
                  width * 0.10,
                  10,
                ),
                child: Row(
                  children: [
                    _Avatar(avatarUrl: widget.avatarUrl, size: height * 0.4212),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.content,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                            decoration: TextDecoration.none,
                            shadows: [
                              Shadow(
                                color: Colors.black54,
                                offset: Offset(0, 1),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Positioned(
      top: top,
      left: 0,
      right: 0,
      height: height,
      // Overlay sits in MaterialApp.builder, outside any route Material.
      // Without this, debug builds paint yellow underlines under the text.
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(child: banner),
            if (allowTap)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      PattiRoomNavigator.openRoom(context, roomId, ref: ref),
                ),
              ),
            Positioned(
              top: 4,
              right: 6,
              child: GestureDetector(
                onTap: widget.onOff,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Off',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FallbackBanner extends StatelessWidget {
  const _FallbackBanner();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFFFF8A3D), Color(0xFFFF4F9A)],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.avatarUrl, required this.size});

  final String? avatarUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = MediaUrlUtil.nullableMediaUrl(avatarUrl) ?? '';
    final side = size.clamp(34.0, 45.4);
    const fallback = ColoredBox(
      color: Color(0xFF3A2A28),
      child: Icon(Icons.person, color: Colors.white70, size: 19.4),
    );
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF2A2A2A),
        border: Border.all(color: const Color(0xFFFFD700), width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      // ClipOval keeps the photo inside the circle. A circular
      // Container clip can leave the square image edges visible,
      // which shows the yellow ring on the left and right.
      child: ClipOval(
        child: SizedBox.expand(
          child: url.isEmpty
              ? fallback
              : AppNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  width: side,
                  height: side,
                  fadeInDuration: Duration.zero,
                  transformWidth: 120,
                  transformHeight: 120,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
