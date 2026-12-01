import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class RoomToolbarButton extends StatelessWidget {
  const RoomToolbarButton({
    super.key,
    required this.onTap,
    this.onLongPress,
    this.icon,
    this.assetPath,
    this.style = RoomToolbarButtonStyle.outline,
    this.iconColor = const Color(0xFFFFFFFF),
    this.width = 42,
    this.height = 42,
    this.glowColor = const Color(0x26FFFFFF),
    this.badgeCount,
    // Legacy square size — prefer [width]/[height].
    this.size,
  });

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final IconData? icon;
  final String? assetPath;
  final RoomToolbarButtonStyle style;
  final Color iconColor;
  final double width;
  final double height;
  final Color glowColor;
  final int? badgeCount;
  final double? size;

  double get _w => size ?? width;
  double get _h => size ?? height;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: switch (style) {
        RoomToolbarButtonStyle.gift => _GiftButton(
          assetPath: assetPath!,
          size: _w,
        ),
        RoomToolbarButtonStyle.game => _GameButton(
          assetPath: assetPath!,
          size: _w,
        ),
        RoomToolbarButtonStyle.circle ||
        RoomToolbarButtonStyle.badge => _FrostDiscButton(
          icon: icon,
          assetPath: assetPath,
          iconColor: iconColor,
          size: _w,
          badgeCount: style == RoomToolbarButtonStyle.badge ? badgeCount : null,
        ),
        RoomToolbarButtonStyle.outline => _OutlineIconButton(
          icon: icon,
          assetPath: assetPath,
          iconColor: iconColor,
          width: _w,
          height: _h,
          badgeCount: badgeCount,
        ),
      },
    );
  }
}

enum RoomToolbarButtonStyle { outline, circle, gift, game, badge }

/// Reference bottom-nav look: crisp outline SVG/icon, no frost disc.
class _OutlineIconButton extends StatelessWidget {
  const _OutlineIconButton({
    required this.iconColor,
    required this.width,
    required this.height,
    this.icon,
    this.assetPath,
    this.badgeCount,
  });

  final IconData? icon;
  final String? assetPath;
  final Color iconColor;
  final double width;
  final double height;
  final int? badgeCount;

  bool get _isSvg =>
      assetPath != null && assetPath!.toLowerCase().endsWith('.svg');

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (assetPath != null) {
      if (_isSvg) {
        content = SvgPicture.asset(
          assetPath!,
          width: width,
          height: height,
          fit: BoxFit.contain,
          // Keep baked SVG colors (white / gold chair); only tint Material icons.
          colorFilter: null,
        );
      } else {
        // Colored PNG assets (e.g. glossy gold seat) keep their own colors —
        // do not force a white ColorFilter over them.
        content = Image.asset(
          assetPath!,
          width: width,
          height: height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
        );
      }
    } else {
      content = Icon(icon, color: iconColor, size: width * 0.78);
    }

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        // No soft box-shadow glow — it blurred every scroll/frame and made
        // the bottom bar feel sticky when shifting the room UI.
        SizedBox(
          width: width,
          height: height,
          child: Center(child: content),
        ),
        if (badgeCount != null && badgeCount! > 0)
          Positioned(
            top: -3,
            right: -4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16),
              height: 16,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B30),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1.2),
              ),
              child: Text(
                badgeCount! > 99 ? '99+' : '$badgeCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Legacy dark grey frosted disc (kept for optional seated emoji/mic).
class _FrostDiscButton extends StatelessWidget {
  const _FrostDiscButton({
    required this.iconColor,
    required this.size,
    this.icon,
    this.assetPath,
    this.badgeCount,
  });

  final IconData? icon;
  final String? assetPath;
  final Color iconColor;
  final double size;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    final iconSize = size * 0.46;
    final Widget content;
    if (assetPath != null) {
      content = ColorFiltered(
        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
        child: Image.asset(
          assetPath!,
          width: iconSize,
          height: iconSize,
          fit: BoxFit.contain,
          gaplessPlayback: true,
        ),
      );
    } else {
      content = Icon(icon, color: iconColor, size: iconSize);
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xB22A2A2E),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(child: content),
        ),
        if (badgeCount != null && badgeCount! > 0)
          Positioned(
            top: -2,
            right: -2,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16),
              height: 16,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B30),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1.2),
              ),
              child: Text(
                badgeCount! > 99 ? '99+' : '$badgeCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GiftButton extends StatelessWidget {
  const _GiftButton({required this.assetPath, required this.size});

  final String assetPath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final giftSize = size + 6;
    return SizedBox(
      width: giftSize,
      height: giftSize,
      child: Image.asset(assetPath, fit: BoxFit.contain, gaplessPlayback: true),
    );
  }
}

class _GameButton extends StatelessWidget {
  const _GameButton({required this.assetPath, required this.size});

  final String assetPath;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size + 2,
      height: size + 2,
      child: Image.asset(
        assetPath,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      ),
    );
  }
}
