import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/providers/provider_cache.dart';
import 'package:sk_live/core/providers/user_vip_level_cache.dart';
import 'package:sk_live/core/services/hive_cache_service.dart';
import 'package:sk_live/core/util/silent_connection_error.dart';
import 'package:sk_live/core/util/svga_cache.dart';
import 'auth_provider.dart';
import 'inventory_provider.dart';

final supabase = Supabase.instance.client;

class VipPlan {
  final String id;
  final int level;
  final String name;
  final int priceCoins;
  final int durationDays;
  final String? imageUrl;
  final String? lottieUrl;
  final String? nameColor;
  final Map<String, bool> features;

  VipPlan({
    required this.id,
    required this.level,
    required this.name,
    required this.priceCoins,
    this.durationDays = 30,
    this.imageUrl,
    this.lottieUrl,
    this.nameColor,
    required this.features,
  });

  factory VipPlan.fromMap(Map<String, dynamic> map) {
    final features = <String, bool>{};
    map.forEach((key, value) {
      if (key.startsWith('has_') && value is bool) {
        features[key] = value;
      }
    });

    return VipPlan(
      id: map['id'],
      level: map['level'],
      name: map['name'],
      priceCoins: map['price_coins'],
      durationDays: map['duration_days'] ?? 30,
      imageUrl: map['image_url'],
      lottieUrl: map['lottie_url'],
      nameColor: map['name_color']?.toString(),
      features: features,
    );
  }
}

class VipFeatureDetail {
  final String key;
  final String name;
  final String description;
  final String category;
  final String? imageUrl;
  final String? lottieUrl;

  VipFeatureDetail({
    required this.key,
    required this.name,
    required this.description,
    required this.category,
    this.imageUrl,
    this.lottieUrl,
  });

  factory VipFeatureDetail.fromMap(Map<String, dynamic> map) {
    return VipFeatureDetail(
      key: map['key'],
      name: map['name'],
      description: map['description'],
      category: map['category'],
      imageUrl: map['image_url'],
      lottieUrl: map['lottie_url'],
    );
  }
}

class VipLevelUiArt {
  const VipLevelUiArt({
    this.listingBgUrl = '',
    this.titleUrl = '',
    this.dividerUrl = '',
    this.micWaveUrl = '',
  });

  final String listingBgUrl;
  final String titleUrl;
  final String dividerUrl;
  final String micWaveUrl;
}

class VipUiAssets {
  const VipUiAssets({
    this.pageBgUrl = '',
    this.byLevel = const <int, VipLevelUiArt>{},
  });

  final String pageBgUrl;
  final Map<int, VipLevelUiArt> byLevel;

  VipLevelUiArt forLevel(int level) =>
      byLevel[level] ?? const VipLevelUiArt();
}

final vipUiAssetsProvider = FutureProvider<VipUiAssets>((ref) async {
  cacheFamilyEntry(ref, ttl: const Duration(minutes: 10));
  try {
    List<dynamic> response;
    try {
      response = await supabase
          .from('vip_ui_assets')
          .select(
            'level, page_bg_url, listing_bg_url, title_url, divider_url, mic_wave_url',
          )
          .order('level', ascending: true);
    } catch (_) {
      // Column lands with 20261228220000_vip_mic_wave.sql. Older DBs still
      // serve the rest of the VIP page art.
      response = await supabase
          .from('vip_ui_assets')
          .select('level, page_bg_url, listing_bg_url, title_url, divider_url')
          .order('level', ascending: true);
    }
    var pageBgUrl = '';
    final byLevel = <int, VipLevelUiArt>{};
    for (final row in response) {
      final map = Map<String, dynamic>.from(row as Map);
      final level = (map['level'] as num?)?.toInt() ?? -1;
      if (level == 0) {
        pageBgUrl = map['page_bg_url']?.toString().trim() ?? '';
        continue;
      }
      if (level < 1) continue;
      byLevel[level] = VipLevelUiArt(
        listingBgUrl: map['listing_bg_url']?.toString().trim() ?? '',
        titleUrl: map['title_url']?.toString().trim() ?? '',
        dividerUrl: map['divider_url']?.toString().trim() ?? '',
        micWaveUrl: map['mic_wave_url']?.toString().trim() ?? '',
      );
    }
    return VipUiAssets(pageBgUrl: pageBgUrl, byLevel: byLevel);
  } catch (e) {
    debugPrint('VIP UI assets unavailable: $e');
    return const VipUiAssets();
  }
});

final vipPlansProvider = FutureProvider<List<VipPlan>>((ref) async {
  cacheFamilyEntry(ref, ttl: const Duration(minutes: 10));
  final response = await supabase
      .from('vip_plans')
      .select()
      .order('level', ascending: true);

  return (response as List).map((e) => VipPlan.fromMap(e)).toList();
});

final vipFeatureDetailsProvider = FutureProvider<List<VipFeatureDetail>>((
  ref,
) async {
  final response = await supabase.from('vip_feature_details').select();
  return (response as List).map((e) => VipFeatureDetail.fromMap(e)).toList();
});

final vipLevelAssetsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final response = await supabase
      .from('shop_items')
      .select('*, shop_categories(name)')
      .eq('is_active', true)
      .or('source_type.eq.vip,name.ilike.VIP%');

  return (response as List).map((e) {
    final catName =
        e['shop_categories']?['name']?.toString().toLowerCase() ?? '';
    String featureKey = 'unknown';
    if (catName.contains('frame')) featureKey = 'has_exclusive_frame';
    if (catName.contains('entrance')) featureKey = 'has_entrance_show';
    if (catName.contains('profile card background'))
      featureKey = 'has_distinguished_card';
    if (catName.contains('vip titles')) featureKey = 'has_vip_title';
    if (catName.contains('bubble')) featureKey = 'has_chat_bubble';

    int level = (e['required_vip_level'] as num?)?.toInt() ?? 0;
    if (level == 0) {
      final name = e['name']?.toString() ?? '';
      final match = RegExp(r'VIP\s*(\d+)').firstMatch(name);
      if (match != null) {
        level = int.parse(match.group(1)!);
      }
    }

    return {
      'feature_key': featureKey,
      'level': level,
      'image_url': e['image_url'],
      'svga_url': e['svga_url'],
      'name': e['name'],
    };
  }).toList();
});

final userVipProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final userId = supabase.auth.currentUser?.id;
  if (userId == null) return Stream.value(null);

  return realtimeWithFallback<Map<String, dynamic>?>(
    fetch: () async {
      final row = await supabase
          .from('users')
          .select()
          .eq('id', userId)
          .maybeSingle();
      return row == null ? null : Map<String, dynamic>.from(row);
    },
    realtime: () => supabase
        .from('users')
        .stream(primaryKey: ['id'])
        .eq('id', userId)
        .map((event) => event.isEmpty ? null : event.first),
  );
});

final vipPurchaseControllerProvider = Provider(
  (ref) => VipPurchaseController(ref),
);

class VipPurchaseController {
  final Ref ref;
  VipPurchaseController(this.ref);

  Future<bool> purchaseVip(VipPlan plan) async {
    try {
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) return false;

      final response = await supabase.rpc(
        'purchase_vip',
        params: {'p_user_id': userId, 'p_plan_id': plan.id},
      );

      if (response['success'] == false) {
        throw response['message'] ?? 'Purchase failed';
      }

      UserVipLevelCache.forget(userId);
      await HiveCacheService.clearUserMedia(userId);
      ref.invalidate(userProfileProvider);
      invalidateUserInventoryCaches(ref.invalidate, userId);

      return true;
    } catch (e) {
      debugPrint('VIP Purchase Error: $e');
      rethrow;
    }
  }
}

const forbiddenVipPrivileges = [
  'has_rare_vehicle',
  'has_discount',
  'has_mic_emojis',
  'has_privilege_gift',
  'has_special_gift',
  'has_invisibility',
];

final vipBadgeProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  if (level <= 0) return null;
  try {
    final res = await supabase
        .from('vip_plans')
        .select('image_url')
        .eq('level', level)
        .maybeSingle();

    return res?['image_url'] as String?;
  } catch (e) {
    debugPrint('Error fetching VIP badge: $e');
    return null;
  }
});

final vipFrameProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  if (level <= 0) return null;
  try {
    final res = await supabase
        .from('shop_items')
        .select('image_url, shop_categories(name)')
        .eq('source_type', 'vip')
        .eq('required_vip_level', level)
        .order('id', ascending: true);

    final filtered = (res as List)
        .where(
          (e) => e['shop_categories']['name'].toString().toLowerCase().contains(
            'frame',
          ),
        )
        .toList();

    return filtered.isNotEmpty ? filtered.first['image_url'] as String? : null;
  } catch (e) {
    debugPrint('Error fetching VIP frame: $e');
    return null;
  }
});

/// VIP pack "profile card background" — static image and/or SVGA frame.
class VipCardMedia {
  const VipCardMedia({this.imageUrl, this.svgaUrl});

  final String? imageUrl;
  final String? svgaUrl;

  bool get hasImage => imageUrl != null && imageUrl!.trim().isNotEmpty;
  bool get hasSvga => svgaUrl != null && svgaUrl!.trim().isNotEmpty;
  bool get hasAny => hasImage || hasSvga;
}

bool _isProfileCardCategory(dynamic categories) {
  final name = categories is Map
      ? categories['name']?.toString().toLowerCase() ?? ''
      : '';
  return name.contains('profile card');
}

VipCardMedia? _vipCardMediaFromShopRow(Map row) {
  final media = VipCardMedia(
    imageUrl: row['image_url']?.toString(),
    svgaUrl: row['svga_url']?.toString(),
  );
  return media.hasAny ? media : null;
}

final vipCardMediaProvider = FutureProvider.autoDispose
    .family<VipCardMedia?, int>((ref, level) async {
      cacheFamilyEntry(ref);
      if (level <= 0) return null;
      try {
        final res = await supabase
            .from('shop_items')
            .select(
              'image_url, svga_url, required_vip_level, shop_categories(name)',
            )
            .eq('is_active', true)
            .or('source_type.eq.vip,name.ilike.VIP%')
            .lte('required_vip_level', level)
            .order('required_vip_level', ascending: false);

        for (final row in res as List) {
          if (!_isProfileCardCategory(row['shop_categories'])) continue;
          final media = _vipCardMediaFromShopRow(
            Map<String, dynamic>.from(row as Map),
          );
          if (media != null) return media;
        }
        return null;
      } catch (e) {
        debugPrint('Error fetching VIP card media: $e');
        return null;
      }
    });

/// Equipped inventory "profile card background" for [userId], if any.
final equippedProfileCardMediaProvider = FutureProvider.autoDispose
    .family<VipCardMedia?, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      if (userId.isEmpty) return null;
      try {
        final nowIso = DateTime.now().toIso8601String();
        // Prefer filtered inner join (small payload). Fall back if PostgREST
        // rejects the nested filter on this project.
        List res;
        try {
          final filtered = await supabase
              .from('user_inventory')
              .select(
                'shop_items!inner(image_url, svga_url, shop_categories!inner(name))',
              )
              .eq('user_id', userId)
              .eq('is_equipped', true)
              .or('expires_at.is.null,expires_at.gt.$nowIso')
              .ilike('shop_items.shop_categories.name', '%profile card%')
              .limit(1);
          res = List<dynamic>.from(filtered as List);
        } catch (_) {
          final all = await supabase
              .from('user_inventory')
              .select(
                'shop_items(image_url, svga_url, shop_categories(name))',
              )
              .eq('user_id', userId)
              .eq('is_equipped', true)
              .or('expires_at.is.null,expires_at.gt.$nowIso');
          res = List<dynamic>.from(all as List);
        }

        for (final row in res) {
          final shop = row['shop_items'];
          if (shop is! Map) continue;
          if (!_isProfileCardCategory(shop['shop_categories'])) continue;
          final media = _vipCardMediaFromShopRow(
            Map<String, dynamic>.from(shop),
          );
          if (media != null) return media;
        }
        return null;
      } catch (e) {
        debugPrint('Error fetching equipped profile card: $e');
        return null;
      }
    });

/// Kick off SVGA disk/memory warm without blocking the sheet UI.
void prefetchVipCardMedia(VipCardMedia? media) {
  if (media == null || !media.hasAny) return;
  final svga = media.svgaUrl?.trim();
  if (svga == null || svga.isEmpty) return;
  SvgaCache.pin([svga]);
  unawaited(() async {
    try {
      await SvgaCache.load(svga);
    } catch (_) {}
  }());
}

final vipCardProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  final media = await ref.watch(vipCardMediaProvider(level).future);
  return media?.hasImage == true ? media!.imageUrl : null;
});
