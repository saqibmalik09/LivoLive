import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/providers/user_vip_level_cache.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/vip_name_color.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

/// Custom VIP speaking art, painted at the same box as the default seat waves.
class VipMicWave extends StatelessWidget {
  const VipMicWave({
    super.key,
    required this.url,
    required this.size,
  });

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final resolved = MediaUrlUtil.publicAssetUrl(trimmed);
    return SizedBox(
      width: size,
      height: size,
      child: _media(resolved),
    );
  }

  Widget _media(String resolved) {
    if (MediaUrlUtil.isSvgaUrl(resolved)) {
      return RaveSVGAPlayer(
        resUrl: resolved,
        repeat: true,
        fit: BoxFit.contain,
      );
    }
    if (MediaUrlUtil.isSvgUrl(resolved)) {
      return SvgPicture.network(
        resolved,
        fit: BoxFit.contain,
        width: size,
        height: size,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    }
    return AppNetworkImage(
      imageUrl: resolved,
      width: size,
      height: size,
      fit: BoxFit.contain,
      enableTransform: !MediaUrlUtil.isGifUrl(resolved),
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

/// Active VIP mic-wave URL for a seated user. Empty means default waves only.
String vipMicWaveUrlForSeatUser({
  required Map<String, dynamic> user,
  required VipUiAssets assets,
}) {
  final userId = user['id']?.toString() ?? user['user_id']?.toString() ?? '';
  final cached = userId.isEmpty ? null : UserVipLevelCache.now(userId);
  final level =
      cached?.vipLevel ?? (user['vip_level'] as num?)?.toInt() ?? 0;
  final until = cached?.vipUntil ?? parseVipUntil(user['vip_until']);
  if (!vipNameColorActive(vipLevel: level, vipUntil: until)) return '';
  return assets.forLevel(level).micWaveUrl.trim();
}
