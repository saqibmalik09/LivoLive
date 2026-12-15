import 'package:flutter/material.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';

/// Static listing-card cover frame. Never plays SVGA in scroll feeds.
class RoomListingCoverFrame extends StatelessWidget {
  const RoomListingCoverFrame({
    super.key,
    required this.frameUrl,
    this.tag,
    this.scale = 1.0,
  });

  final String frameUrl;
  final String? tag;
  final double scale;

  static String? activeUrl(Map<String, dynamic>? room) {
    if (room == null) return null;
    final url = room['cover_frame_url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    final expRaw = room['cover_frame_expires_at'];
    if (expRaw != null) {
      final exp = DateTime.tryParse(expRaw.toString());
      if (exp != null && !exp.isAfter(DateTime.now().toUtc())) {
        return null;
      }
    }
    return url;
  }

  static String? activeTag(Map<String, dynamic>? room) {
    if (activeUrl(room) == null) return null;
    final tag = room?['cover_frame_tag']?.toString().trim() ?? '';
    return tag.isEmpty ? null : tag;
  }

  @override
  Widget build(BuildContext context) {
    final url = frameUrl.trim();
    if (url.isEmpty) return const SizedBox.shrink();

    Widget frame = IgnorePointer(
      child: AppNetworkImage(
        imageUrl: url,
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

    if (scale != 1.0) {
      frame = Transform.scale(scale: scale, child: frame);
    }

    final chip = tag?.trim();
    return Stack(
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
    );
  }
}
