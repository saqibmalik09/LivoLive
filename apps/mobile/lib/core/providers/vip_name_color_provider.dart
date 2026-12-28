import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/provider_cache.dart';
import 'package:sk_live/core/providers/user_vip_level_cache.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/core/util/vip_name_color.dart';

export 'package:sk_live/core/providers/user_vip_level_cache.dart';

final vipNameColorsByLevelProvider = Provider<Map<int, Color>>((ref) {
  final plans = ref.watch(vipPlansProvider).value ?? const <VipPlan>[];
  final colors = <int, Color>{};
  for (final plan in plans) {
    final color = parseVipNameColor(plan.nameColor);
    if (color != null) colors[plan.level] = color;
  }
  return colors;
});

final userVipIdentityProvider = FutureProvider.autoDispose
    .family<UserVipIdentity, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      if (userId.isEmpty) return const UserVipIdentity(vipLevel: 0);
      return UserVipLevelCache.forUser(userId);
    });

Color? vipNameColorForIdentity({
  required Map<int, Color> colorsByLevel,
  required UserVipIdentity identity,
}) {
  if (!vipNameColorActive(
    vipLevel: identity.vipLevel,
    vipUntil: identity.vipUntil,
  )) {
    return null;
  }
  return colorsByLevel[identity.vipLevel];
}
