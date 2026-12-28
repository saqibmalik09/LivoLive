import 'package:flutter/material.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/features/auth/presentation/widgets/vip/vip_feature_icon.dart';

class VipPrivilegeSection extends StatelessWidget {
  const VipPrivilegeSection({
    super.key,
    required this.allFeatures,
    required this.currentPlan,
    required this.levelAssets,
    required this.onFeatureTap,
  });

  final List<VipFeatureDetail> allFeatures;
  final VipPlan currentPlan;
  final List<Map<String, dynamic>> levelAssets;
  final void Function(
    VipFeatureDetail feature,
    bool isUnlocked,
    String? displayUrl,
    String? displaySvga,
  )
  onFeatureTap;

  @override
  Widget build(BuildContext context) {
    final privileges = allFeatures
        .where((f) => !forbiddenVipPrivileges.contains(f.key))
        .toList();

    var unlocked = 0;
    for (final f in privileges) {
      if (currentPlan.features[f.key] == true) unlocked++;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        children: [
          _SectionHeader(
            title: context.l10n.vip_royalPrivileges,
            countLabel: '$unlocked/${privileges.length}',
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 18,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: privileges.length,
            itemBuilder: (context, index) {
              final feature = privileges[index];
              final isUnlocked = currentPlan.features[feature.key] ?? false;
              final display = _resolveAsset(
                feature.key,
                levelAssets,
                currentPlan.level,
              );

              return GestureDetector(
                onTap: () =>
                    onFeatureTap(feature, isUnlocked, display.$1, display.$2),
                child: Column(
                  children: [
                    SizedBox(
                      height: 72,
                      width: 72,
                      child: _FeaturePreview(
                        featureKey: feature.key,
                        isUnlocked: isUnlocked,
                        displayUrl: display.$1,
                        iconSize: 36,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      feature.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isUnlocked
                            ? Colors.white.withValues(alpha: 0.92)
                            : Colors.white.withValues(alpha: 0.38),
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.countLabel});

  final String title;
  final String countLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFE8C98A),
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          countLabel,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _FeaturePreview extends StatelessWidget {
  const _FeaturePreview({
    required this.featureKey,
    required this.isUnlocked,
    required this.displayUrl,
    required this.iconSize,
  });

  final String featureKey;
  final bool isUnlocked;
  final String? displayUrl;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    if (displayUrl != null && displayUrl!.isNotEmpty) {
      return Opacity(
        opacity: isUnlocked ? 1 : 0.38,
        child: AppNetworkImage(
          imageUrl: displayUrl!,
          fit: BoxFit.contain,
          errorWidget: (_, __, ___) => Icon(
            vipFeatureIcon(featureKey),
            color: isUnlocked ? const Color(0xFFFFD700) : Colors.white24,
            size: iconSize,
          ),
        ),
      );
    }
    return Icon(
      vipFeatureIcon(featureKey),
      color: isUnlocked ? const Color(0xFFFFD700) : Colors.white24,
      size: iconSize,
    );
  }
}

(String?, String?) _resolveAsset(
  String featureKey,
  List<Map<String, dynamic>> levelAssets,
  int level,
) {
  try {
    final asset = levelAssets.firstWhere(
      (a) => a['feature_key'] == featureKey && a['level'] == level,
    );
    return (asset['image_url']?.toString(), asset['svga_url']?.toString());
  } catch (_) {
    return (null, null);
  }
}
