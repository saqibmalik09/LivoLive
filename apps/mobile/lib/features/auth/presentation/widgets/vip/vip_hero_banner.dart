import 'package:flutter/material.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/features/auth/presentation/widgets/vip/vip_art.dart';
import 'package:sk_live/features/auth/presentation/widgets/vip/vip_assets.dart';

class VipHeroBanner extends StatelessWidget {
  const VipHeroBanner({
    super.key,
    required this.level,
    required this.levelIndex,
    required this.unlockedCount,
    required this.totalCount,
    this.art = const VipLevelUiArt(),
  });

  final int level;
  final int levelIndex;
  final int unlockedCount;
  final int totalCount;
  final VipLevelUiArt art;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : width * 729 / 1080;
        return SizedBox(
          width: width,
          height: height,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: VipArt(
                  localAsset: VipAssets.listingAsset(level),
                  remoteUrl: art.listingBgUrl,
                  fit: BoxFit.contain,
                ),
              ),
              Positioned(
                left: width * 0.22,
                right: width * 0.22,
                bottom: height * 0.14,
                child: VipArt(
                  localAsset: VipAssets.titleAsset(level),
                  remoteUrl: art.titleUrl,
                  fit: BoxFit.contain,
                  height: height * 0.12,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
