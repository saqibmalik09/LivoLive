import 'package:flutter/material.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/core/widgets/svga_player_muted.dart';

/// Cover frame overlay for Hot / Party listing cards only (never seat avatars).
/// Plays the SVGA when the room has one, so a listing preview cannot hide the
/// cover. Falls back to the static image when there is no SVGA.
/// [scale] overscales so CDN frames with inner padding hug the cover.
class RoomListingCoverFrame extends StatelessWidget {
  const RoomListingCoverFrame({
    super.key,
    this.frameUrl,
    this.svgaUrl,
    this.tag,
    this.scale = 1.0,
  });

  /// Convenience for list cards that already have the room map.
  factory RoomListingCoverFrame.forRoom(
    Map<String, dynamic> room, {
    double scale = 1.0,
  }) {
    return RoomListingCoverFrame(
      frameUrl: activeImageUrl(room),
      svgaUrl: activeSvgaUrl(room),
      tag: activeTag(room),
      scale: scale,
    );
  }

  final String? frameUrl;
  final String? svgaUrl;
  final String? tag;
  final double scale;

  static bool _notExpired(Map<String, dynamic>? room) {
    if (room == null) return false;
    final expRaw = room['cover_frame_expires_at'];
    if (expRaw == null) return true;
    final exp = DateTime.tryParse(expRaw.toString());
    if (exp == null) return true;
    final expUtc = exp.isUtc ? exp : exp.toUtc();
    return expUtc.isAfter(DateTime.now().toUtc());
  }

  static bool isActive(Map<String, dynamic>? room) {
    if (room == null || !_notExpired(room)) return false;
    return activeSvgaUrl(room) != null || activeImageUrl(room) != null;
  }

  /// Static preview / image overlay URL (never an `.svga`).
  static String? activeImageUrl(Map<String, dynamic>? room) {
    if (room == null || !_notExpired(room)) return null;
    final url = room['cover_frame_url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    if (MediaUrlUtil.isSvgaUrl(url) || MediaUrlUtil.isVideoUrl(url)) {
      return null;
    }
    return url;
  }

  /// Animated frame URL for listing overlay.
  static String? activeSvgaUrl(Map<String, dynamic>? room) {
    if (room == null || !_notExpired(room)) return null;
    final dedicated = room['cover_frame_svga_url']?.toString().trim() ?? '';
    if (dedicated.isNotEmpty && MediaUrlUtil.isSvgaUrl(dedicated)) {
      return dedicated;
    }
    final url = room['cover_frame_url']?.toString().trim() ?? '';
    if (url.isNotEmpty && MediaUrlUtil.isSvgaUrl(url)) return url;
    return null;
  }

  /// Back-compat for callers that only check a single URL.
  static String? activeUrl(Map<String, dynamic>? room) {
    return activeSvgaUrl(room) ?? activeImageUrl(room);
  }

  static String? activeTag(Map<String, dynamic>? room) {
    if (!isActive(room)) return null;
    final tag = room?['cover_frame_tag']?.toString().trim() ?? '';
    return tag.isEmpty ? null : tag;
  }

  @override
  Widget build(BuildContext context) {
    final svga = svgaUrl?.trim() ?? '';
    final image = frameUrl?.trim() ?? '';
    // SVGA sprites keep a transparent center. A listing PNG saved from a
    // transparency preview is opaque and covers the room photo.
    final playSvga = svga.isNotEmpty && MediaUrlUtil.isSvgaUrl(svga);

    if (!playSvga && image.isEmpty) return const SizedBox.shrink();

    Widget frame;
    if (playSvga) {
      frame = SizedBox.expand(
        child: SVGAPlayerMuted(resUrl: svga, fit: BoxFit.fill),
      );
    } else {
      frame = SizedBox.expand(
        child: AppNetworkImage(
          imageUrl: image,
          fit: BoxFit.fill,
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          gaplessPlayback: true,
          // Bound decode for feed cards — keeps Hot scroll smooth.
          transformWidth: 512,
          transformHeight: 512,
          memCacheWidth: 512,
          memCacheHeight: 512,
        ),
      );
    }

    if (scale != 1.0) {
      frame = Transform.scale(scale: scale, child: frame);
    }

    final chip = tag?.trim();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          frame,
          if (chip != null && chip.isNotEmpty)
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5B400),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  chip.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
