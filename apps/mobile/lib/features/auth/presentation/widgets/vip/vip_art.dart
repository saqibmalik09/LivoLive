import 'package:flutter/material.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';

/// Remote dashboard art when a URL is set, otherwise the bundled VIP asset.
class VipArt extends StatelessWidget {
  const VipArt({
    super.key,
    required this.localAsset,
    this.remoteUrl,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.alignment = Alignment.center,
  });

  final String localAsset;
  final String? remoteUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final url = remoteUrl?.trim() ?? '';
    final local = Image.asset(
      localAsset,
      fit: fit,
      width: width,
      height: height,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => SizedBox(width: width, height: height),
    );
    if (url.isEmpty) return local;
    return AppNetworkImage(
      imageUrl: url,
      fit: fit,
      width: width,
      height: height,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      errorWidget: (_, __, ___) => local,
    );
  }
}
