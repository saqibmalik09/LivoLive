import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/providers/seat_wear_cache.dart';
import 'package:sk_live/core/providers/user_vip_level_cache.dart';
import 'package:sk_live/core/services/hive_cache_service.dart';
import 'package:sk_live/core/providers/provider_cache.dart';
import 'package:sk_live/core/services/app_telemetry.dart';
import 'auth_provider.dart';
import 'level_config_provider.dart';

final supabase = Supabase.instance.client;

final userStatsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      try {
        final followingCount = await supabase
            .from('follows')
            .count(CountOption.exact)
            .eq('follower_id', userId);

        final followersCount = await supabase
            .from('follows')
            .count(CountOption.exact)
            .eq('following_id', userId);

        final profileRes = await supabase
            .from('users')
            .select('charm_value')
            .eq('id', userId)
            .single();
        final charmValue = profileRes['charm_value'] as int? ?? 0;

        return {
          'following': followingCount,
          'followers': followersCount,
          'charm': charmValue,
          'visits': await _fetchProfileVisitCount(userId),
        };
      } catch (e) {
        return {'following': 0, 'followers': 0, 'charm': 0, 'visits': 0};
      }
    });

Future<int> _fetchProfileVisitCount(String userId) async {
  try {
    final res = await supabase.rpc(
      'get_profile_visit_count',
      params: {'p_profile_id': userId},
    );
    if (res is int) return res;
    if (res is num) return res.toInt();
    return int.tryParse(res?.toString() ?? '') ?? 0;
  } catch (e) {
    debugPrint('[profile] visit count failed: $e');
    return 0;
  }
}

Future<void> recordProfileVisit(String profileId) async {
  final me = supabase.auth.currentUser?.id;
  if (me == null || me == profileId || profileId.isEmpty) return;
  try {
    await supabase.rpc(
      'record_profile_visit',
      params: {'p_profile_id': profileId},
    );
  } catch (e) {
    debugPrint('[profile] record visit failed: $e');
  }
}

final currentUserStatsProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final userProfile = ref.watch(userProfileProvider);
  final userId = userProfile.value?['id'];

  if (userId == null) {
    return {'following': 0, 'followers': 0, 'charm': 0, 'visits': 0};
  }

  return await ref.watch(userStatsProvider(userId).future);
});

final walletProvider = Provider<Map<String, int>>((ref) {
  final userProfile = ref.watch(userProfileProvider).value;

  return {
    'coins': userProfile?['coins'] as int? ?? 0,
    'diamonds': userProfile?['diamonds'] as int? ?? 0,
  };
});

final canAccessDiamondsProvider = FutureProvider<bool>((ref) async {
  final authState = ref.watch(authStateProvider);
  final userId = authState.value?.session?.user.id;
  if (userId == null) return false;

  try {
    final host = await supabase
        .from('agency_members')
        .select('id')
        .eq('user_id', userId)
        .maybeSingle();
    if (host != null) return true;

    final agency = await supabase
        .from('agencies')
        .select('id')
        .eq('owner_id', userId)
        .maybeSingle();
    if (agency != null) return true;

    final staff = await supabase
        .from('business_staff')
        .select('id')
        .eq('user_id', userId)
        .eq('is_active', true)
        .maybeSingle();
    return staff != null;
  } catch (e) {
    debugPrint('canAccessDiamondsProvider: $e');
    return false;
  }
});

final wealthBadgeProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  try {
    final response = await supabase
        .from('level_configs')
        .select('badge_url')
        .eq('category', 'user_wealth')
        .eq('level', level)
        .maybeSingle();
    return response?['badge_url'] as String?;
  } catch (e) {
    debugPrint('Error fetching wealth badge: $e');
    return null;
  }
});

final charmBadgeProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  try {
    final configs = await ref.watch(charmLevelConfigsProvider.future);
    for (final config in configs) {
      if ((config['level'] as num?)?.toInt() == level) {
        final fromAssets = badgeUrlForLevelConfig(UserLevelKind.charm, config);
        if (fromAssets != null && fromAssets.isNotEmpty) return fromAssets;
        break;
      }
    }

    final response = await supabase
        .from('charm_level_assets')
        .select('image_url')
        .eq('level', level)
        .eq('feature_key', 'badge')
        .maybeSingle();
    return response?['image_url'] as String?;
  } catch (e) {
    debugPrint('Error fetching charm badge: $e');
    return null;
  }
});

final roomBadgeProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  try {
    final response = await supabase
        .from('level_configs')
        .select('badge_url')
        .eq('category', 'user_wealth')
        .eq('level', level)
        .maybeSingle();
    return response?['badge_url'] as String?;
  } catch (e) {
    debugPrint('Error fetching room badge: $e');
    return null;
  }
});

final cpBadgeProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, int>((ref, score) async {
      cacheFamilyEntry(ref);
      try {
        final response = await supabase
            .from('cp_level_configs')
            .select('level, badge_url')
            .lte('min_exp', score)
            .order('level', ascending: false)
            .limit(1)
            .maybeSingle();
        return response;
      } catch (e) {
        debugPrint('Error fetching CP badge: $e');
        return null;
      }
    });

final familyBadgeProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  try {
    final response = await supabase
        .from('family_level_assets')
        .select('image_url')
        .eq('feature_key', 'badge')
        .lte('level', level)
        .order('level', ascending: false)
        .limit(1);

    if (response.isNotEmpty) {
      return response[0]['image_url'] as String?;
    }

    final fallbackResponse = await supabase
        .from('family_level_assets')
        .select('image_url')
        .eq('feature_key', 'badge')
        .order('level', ascending: true)
        .limit(1);

    if (fallbackResponse.isNotEmpty) {
      return fallbackResponse[0]['image_url'] as String?;
    }

    return null;
  } catch (e) {
    debugPrint('Error fetching family badge: $e');
    return null;
  }
});

final familyFrameProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  level,
) async {
  cacheFamilyEntry(ref);
  try {
    final response = await supabase
        .from('family_level_assets')
        .select('image_url')
        .eq('feature_key', 'frame')
        .lte('level', level)
        .order('level', ascending: false)
        .limit(1);

    if ((response as List).isNotEmpty) {
      return response[0]['image_url'] as String?;
    }

    final fallbackResponse = await supabase
        .from('family_level_assets')
        .select('image_url')
        .eq('feature_key', 'frame')
        .order('level', ascending: true)
        .limit(1);

    if ((fallbackResponse as List).isNotEmpty) {
      return fallbackResponse[0]['image_url'] as String?;
    }

    return null;
  } catch (e) {
    debugPrint('Error fetching family frame: $e');
    return null;
  }
});

Future<Map<String, dynamic>?> _fetchProfileVipFrame(int vipLevel) async {
  try {
    final res = await supabase
        .from('shop_items')
        .select('id, name, image_url, svga_url, shop_categories(name)')
        .eq('source_type', 'vip')
        .eq('required_vip_level', vipLevel)
        .eq('is_active', true)
        .limit(5);

    for (final row in res as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final catName =
          map['shop_categories']?['name']?.toString().toLowerCase() ?? '';
      if (catName.contains('frame')) return map;
    }
  } catch (e) {
    debugPrint('Error fetching VIP frame for profile: $e');
  }
  return null;
}

List<Map<String, dynamic>> _mapReceivedGiftsSummary(dynamic giftRows) {
  if (giftRows is! List) return [];
  return giftRows.map((row) {
    final m = Map<String, dynamic>.from(row as Map);
    return {
      'id': m['id'],
      'name': m['name'],
      'image_url': m['image_url'],
      'count': (m['count'] as num?)?.toInt() ?? 0,
    };
  }).toList();
}

final publicUserProfileProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      return AppTelemetry.traceAsync(
        'profile_load',
        () => _loadPublicUserProfile(ref, userId),
        keys: {'user_id': userId},
        slowMs: 3000,
      );
    });

const Duration _profileBundleTimeout = Duration(seconds: 6);
const Duration _vipFrameTimeout = Duration(seconds: 3);

/// Opening a seat used to cost nine round trips: the user row, then six queries
/// in parallel, then the CP badge and the VIP frame. On a slow phone connection
/// that is where the twenty-to-forty second wait came from, because the sheet
/// could not paint until the slowest of them answered.
///
/// `profile_card_bundle` answers all of it in one call. If it is unavailable —
/// an older server, or a timeout — the original fan-out still runs, so the card
/// fills in either way.
Future<Map<String, dynamic>?> _loadPublicUserProfile(
  Ref ref,
  String userId,
) async {
  final bundled = await _loadProfileCardBundle(userId);
  if (bundled != null) return bundled;
  return _loadPublicUserProfileFanout(ref, userId);
}

Future<Map<String, dynamic>?> _loadProfileCardBundle(String userId) async {
  Map<String, dynamic> card;
  try {
    final res = await supabase
        .rpc(
          'profile_card_bundle',
          params: {
            'p_user': userId,
            'p_viewer': supabase.auth.currentUser?.id,
          },
        )
        .timeout(_profileBundleTimeout);
    if (res is! Map) return null;
    card = Map<String, dynamic>.from(res);
  } catch (e) {
    debugPrint('[profile] bundle unavailable, falling back: $e');
    return null;
  }

  final cpData = card['cp_data'];
  if (cpData is Map) {
    card['cp_data'] = {
      ...Map<String, dynamic>.from(cpData),
      'days': _daysSince(cpData['created_at']),
    };
  }

  // The bundle lists owned frames; a VIP frame is granted by level rather than
  // owned, so it is still read separately — but only for users who have one.
  final vipLevel = (card['vip_level'] as num?)?.toInt() ?? 0;
  if (vipLevel > 0) {
    final vipFrame = await _fetchProfileVipFrame(
      vipLevel,
    ).timeout(_vipFrameTimeout, onTimeout: () => null);
    if (vipFrame != null) {
      card['frames'] = [
        {
          'id': vipFrame['id'],
          'name': vipFrame['name'],
          'image_url': vipFrame['image_url'],
          'svga_url': vipFrame['svga_url'],
          'is_vip': true,
        },
        ...?(card['frames'] as List?)?.cast<dynamic>(),
      ];
    }
  }

  card['frames'] = _takeMaps(card['frames'], 5);
  card['cars'] = _takeMaps(card['cars'], 5);
  card['gifts'] = _mapReceivedGiftsSummary(card['gifts']).take(10).toList();
  card['total_sent'] = (card['total_sent'] as num?)?.toInt() ?? 0;
  return card;
}

int _daysSince(dynamic rawTimestamp) {
  final raw = rawTimestamp?.toString();
  if (raw == null || raw.isEmpty) return 0;
  final started = DateTime.tryParse(raw)?.toLocal();
  if (started == null) return 0;
  final days = DateTime.now().difference(started).inDays;
  return days < 0 ? 0 : days;
}

List<Map<String, dynamic>> _takeMaps(dynamic rows, int limit) {
  if (rows is! List) return const [];
  return rows
      .whereType<Map>()
      .take(limit)
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
}

Future<Map<String, dynamic>?> _loadPublicUserProfileFanout(
  Ref ref,
  String userId,
) async {
  try {
    final userRes = await supabase
        .from('users')
        .select('*, family:families(id, name, avatar_url)')
        .eq('id', userId)
        .maybeSingle();

    if (userRes == null) return null;

    UserVipLevelCache.rememberMap(Map<String, dynamic>.from(userRes));
    final vipLevel = (userRes['vip_level'] as num?)?.toInt() ?? 0;

    final batch = await Future.wait<dynamic>([
      ref.read(userStatsProvider(userId).future),
      supabase.rpc('user_total_sent', params: {'p_user': userId}),
      supabase
          .from('user_inventory')
          .select(
            'si:shop_items(id, name, image_url, svga_url, category_id, sc:shop_categories(name))',
          )
          .eq('user_id', userId)
          .limit(20),
      supabase.rpc(
        'user_received_gifts_summary',
        params: {'p_user': userId, 'p_limit': 10},
      ),
      supabase
          .from('couples')
          .select(
            '*, user1:user1_id(id, username, avatar_url), user2:user2_id(id, username, avatar_url)',
          )
          .or('user1_id.eq.$userId,user2_id.eq.$userId')
          .maybeSingle(),
      vipLevel > 0
          ? _fetchProfileVipFrame(vipLevel)
          : Future<Map<String, dynamic>?>.value(null),
    ]);

    final stats = batch[0] as Map<String, dynamic>;
    final totalSent = (batch[1] as num?)?.toInt() ?? 0;
    final inventoryRes = batch[2] as List;
    final gifts = _mapReceivedGiftsSummary(batch[3]);
    final coupleRes = batch[4] as Map<String, dynamic>?;
    final vipFrame = batch[5] as Map<String, dynamic>?;

    final List<Map<String, dynamic>> frames = [];
    final List<Map<String, dynamic>> cars = [];

    if (vipFrame != null) {
      frames.add({
        'id': vipFrame['id'],
        'name': vipFrame['name'],
        'image_url': vipFrame['image_url'],
        'svga_url': vipFrame['svga_url'],
        'is_vip': true,
      });
    }

    for (var item in inventoryRes) {
      final si = item['si'] as Map<String, dynamic>?;
      if (si == null) continue;

      final sc = si['sc'] as Map<String, dynamic>?;
      final catName = sc?['name']?.toString().toLowerCase() ?? '';

      if (catName.contains('frame')) {
        frames.add(si);
      } else if (catName.contains('car') ||
          catName.contains('entrance') ||
          catName.contains('ride')) {
        cars.add(si);
      }
    }

    Map<String, dynamic>? cpData;
    if (coupleRes != null) {
      final bool isUser1 = coupleRes['user1_id'] == userId;
      final partner = isUser1 ? coupleRes['user2'] : coupleRes['user1'];
      final int cpLevel = coupleRes['cp_level'] ?? 0;

      String? badgeUrl;
      if (cpLevel > 0) {
        final cpConfig = await supabase
            .from('cp_level_configs')
            .select('badge_url')
            .eq('level', cpLevel)
            .maybeSingle();
        badgeUrl = cpConfig?['badge_url'];
      }

      cpData = {
        'partner': partner,
        'cp_level': cpLevel,
        'cp_exp': coupleRes['cp_exp'],
        'badge_url': badgeUrl,
        'created_at': coupleRes['created_at'],
        'days': () {
          final raw = coupleRes['created_at']?.toString();
          if (raw == null || raw.isEmpty) return 0;
          final started = DateTime.tryParse(raw)?.toLocal();
          if (started == null) return 0;
          final days = DateTime.now().difference(started).inDays;
          return days < 0 ? 0 : days;
        }(),
      };
    }

    return {
      ...userRes,
      'stats': stats,
      'total_sent': totalSent,
      'frames': frames.take(5).toList(),
      'cars': cars.take(5).toList(),
      'gifts': gifts.take(10).toList(),
      'cp_data': cpData,
    };
  } catch (e, st) {
    await AppTelemetry.recordError(
      e,
      st,
      reason: 'publicUserProfileProvider',
      keys: {'user_id': userId},
    );
    debugPrint('Error in publicUserProfileProvider: $e');
    return null;
  }
}

class UserBadgeModel {
  final String name;
  final String imageUrl;
  final int? level;
  final String type;
  final int priority;
  final String? refId;
  final bool isEquipped;

  UserBadgeModel({
    required this.name,
    required this.imageUrl,
    this.level,
    required this.type,
    this.priority = 100,
    this.refId,
    this.isEquipped = false,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'imageUrl': imageUrl,
    'level': level,
    'type': type,
    'priority': priority,
    'refId': refId,
    'isEquipped': isEquipped,
  };

  factory UserBadgeModel.fromJson(Map<String, dynamic> json) {
    return UserBadgeModel(
      name: json['name']?.toString() ?? '',
      imageUrl: (json['imageUrl'] ?? json['image_url'])?.toString() ?? '',
      level: (json['level'] as num?)?.toInt(),
      type: json['type']?.toString() ?? '',
      priority: (json['priority'] as num?)?.toInt() ?? 100,
      refId: json['refId']?.toString(),
      isEquipped: json['isEquipped'] == true,
    );
  }
}

String _shopCategoryName(dynamic raw) {
  if (raw is Map) return raw['name']?.toString() ?? '';
  if (raw is List && raw.isNotEmpty) {
    final first = raw.first;
    if (first is Map) return first['name']?.toString() ?? '';
  }
  return '';
}

bool _inventoryCategoryExcludedFromBadgeRow(String category) {
  final c = category.toLowerCase();
  return c == 'profile photo frame' ||
      c == 'car' ||
      c == 'entrance show' ||
      c.contains('bubble') ||
      c.contains('gift') ||
      c.contains('lucky') ||
      c.contains('profile card');
}

bool _inventoryItemIsTitle(String category, String sourceType, String name) {
  if (_inventoryCategoryExcludedFromBadgeRow(category)) return false;
  final c = category.toLowerCase();
  final n = name.toLowerCase();
  if (c.contains('title') ||
      c.contains('nameplate') ||
      c.contains('name plate')) {
    return true;
  }
  if (n.contains('title')) return true;
  return false;
}

bool _inventoryItemIsMedal(String category, String sourceType) {
  final c = category.toLowerCase();
  final s = sourceType.toLowerCase();
  return s == 'medal' ||
      c.contains('medal') ||
      (c.contains('badge') && !c.contains('title'));
}

Map<String, dynamic>? _asMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is List && raw.isNotEmpty) return _asMap(raw.first);
  return null;
}

Future<List<UserBadgeModel>> fetchUserBadges(
  T Function<T>(ProviderListenable<T> provider) watch,
  String userId,
) async {
  try {
    final List<UserBadgeModel> badges = [];

    final userRes = await supabase
        .from('users')
        .select(
          'wealth_level, charm_level, vip_level, family_id, cp_partner_id',
        )
        .eq('id', userId)
        .maybeSingle();

    if (userRes != null) {
      final wealthLevel = (userRes['wealth_level'] as num?)?.toInt() ?? 1;
      final wealthBadge = await watch(wealthBadgeProvider(wealthLevel).future);
      if (wealthBadge != null && wealthBadge.trim().isNotEmpty) {
        badges.add(
          UserBadgeModel(
            name: 'Wealth Lv.$wealthLevel',
            imageUrl: wealthBadge,
            level: wealthLevel,
            type: 'wealth',
            priority: 1,
          ),
        );
      }

      final charmLevel = (userRes['charm_level'] as num?)?.toInt() ?? 1;
      final charmBadge = await watch(charmBadgeProvider(charmLevel).future);
      if (charmBadge != null && charmBadge.trim().isNotEmpty) {
        badges.add(
          UserBadgeModel(
            name: 'Charm Lv.$charmLevel',
            imageUrl: charmBadge,
            level: charmLevel,
            type: 'charm',
            priority: 2,
          ),
        );
      }

      final vipLevel = (userRes['vip_level'] as num?)?.toInt() ?? 0;
      if (vipLevel > 0) {
        final vipBadge = await supabase
            .from('vip_level_assets')
            .select('image_url')
            .eq('feature_key', 'has_vip_title')
            .eq('level', vipLevel)
            .maybeSingle();

        if (vipBadge?['image_url'] != null) {
          badges.add(
            UserBadgeModel(
              name: 'VIP $vipLevel',
              imageUrl: vipBadge!['image_url'],
              type: 'vip',
              priority: 0,
            ),
          );
        }
      }

      final familyId = userRes['family_id'];
      if (familyId != null) {
        final familyRes = await supabase
            .from('families')
            .select('level')
            .eq('id', familyId)
            .maybeSingle();

        if (familyRes != null) {
          final familyLevel = (familyRes['level'] as num?)?.toInt() ?? 1;
          final familyBadge = await watch(
            familyBadgeProvider(familyLevel).future,
          );
          if (familyBadge != null && familyBadge.trim().isNotEmpty) {
            badges.add(
              UserBadgeModel(
                name: 'Family Lv.$familyLevel',
                imageUrl: familyBadge,
                level: familyLevel,
                type: 'family',
                priority: 4,
              ),
            );
          }
        }
      }

      final coupleRes = await supabase
          .from('couples')
          .select('cp_level')
          .or('user1_id.eq.$userId,user2_id.eq.$userId')
          .maybeSingle();

      if (coupleRes != null) {
        final cpLevel = (coupleRes['cp_level'] as num?)?.toInt() ?? 1;
        final cpConfig = await supabase
            .from('cp_level_configs')
            .select('badge_url')
            .eq('level', cpLevel)
            .maybeSingle();

        if (cpConfig?['badge_url'] != null) {
          badges.add(
            UserBadgeModel(
              name: 'CP Lv.$cpLevel',
              imageUrl: cpConfig!['badge_url'],
              level: cpLevel,
              type: 'cp',
              priority: 3,
            ),
          );
        }
      }

      try {
        Map<String, dynamic>? agency;
        final owned = await supabase
            .from('agencies')
            .select('id, name, owner_id')
            .eq('owner_id', userId)
            .maybeSingle();
        if (owned != null) {
          agency = Map<String, dynamic>.from(owned);
        } else {
          final membership = await supabase
              .from('agency_members')
              .select('agency_id, agencies:agency_id(id, name, owner_id)')
              .eq('user_id', userId)
              .limit(1)
              .maybeSingle();
          final nested = membership?['agencies'];
          if (nested is Map) {
            agency = Map<String, dynamic>.from(nested);
          }
        }

        if (agency != null) {
          final agencyId = agency['id']?.toString() ?? '';
          final agencyName =
              (agency['name']?.toString().trim().isNotEmpty ?? false)
              ? agency['name'].toString().trim()
              : 'Agency';
          final ownerId = agency['owner_id']?.toString() ?? '';

          var totalExp = 0;
          if (ownerId.isNotEmpty) {
            // Summed server-side. This used to select every earning_logs row
            // for the owner and add them up here — a full scan of a 2.4M-row,
            // 431 MB table that returned up to 420k rows to the device and
            // timed out (57014) on the larger agencies.
            final total = await supabase.rpc(
              'agency_total_exp',
              params: <String, dynamic>{'p_owner_id': ownerId},
            );
            totalExp = (total as num?)?.toInt() ?? 0;
          }
          if (agencyId.isNotEmpty) {
            final ranking = await supabase
                .from('agency_rankings')
                .select('score')
                .eq('agency_id', agencyId)
                .eq('ranking_type', 'weekly')
                .maybeSingle();
            final rankScore = (ranking?['score'] as num?)?.toInt() ?? 0;
            if (rankScore > totalExp) totalExp = rankScore;
          }

          final levelConfigs = await watch(agencyLevelConfigsProvider.future);
          final agencyLevel = agencyLevelFromExp(levelConfigs, totalExp);
          final levelConfig = agencyConfigForLevel(levelConfigs, agencyLevel);
          final badgeUrl = levelConfig == null
              ? null
              : agencyBadgeUrl(levelConfig);
          if (badgeUrl != null && badgeUrl.trim().isNotEmpty) {
            badges.add(
              UserBadgeModel(
                name: agencyName,
                imageUrl: badgeUrl,
                level: agencyLevel,
                type: 'agency',
                priority: 5,
                refId: agencyId.isNotEmpty ? agencyId : null,
              ),
            );
          }
        }
      } catch (e) {
        debugPrint('Error fetching agency badge: $e');
      }
    }

    final inventoryRes = await supabase
        .from('user_inventory')
        .select(
          'is_equipped, shop_items(name, image_url, source_type, shop_categories(name))',
        )
        .eq('user_id', userId)
        .or(
          'expires_at.is.null,expires_at.gt.${DateTime.now().toIso8601String()}',
        );

    for (final item in inventoryRes as List) {
      try {
        final si = _asMap(item['shop_items']);
        if (si == null) continue;

        final imageUrl = si['image_url']?.toString().trim() ?? '';
        if (imageUrl.isEmpty) continue;

        final isEquipped = item['is_equipped'] == true;
        final category = _shopCategoryName(si['shop_categories']).toLowerCase();
        final sourceType = si['source_type']?.toString().toLowerCase() ?? '';
        final name = si['name']?.toString() ?? 'Item';

        if (_inventoryItemIsTitle(category, sourceType, name)) {
          // Titles stay equipped-only (nameplate). Medals/badges below levels
          // show whenever the user owns them.
          if (!isEquipped) continue;
          badges.add(
            UserBadgeModel(
              name: name,
              imageUrl: imageUrl,
              type: 'title',
              priority: 35,
              isEquipped: true,
            ),
          );
        } else if (_inventoryItemIsMedal(category, sourceType)) {
          badges.add(
            UserBadgeModel(
              name: name,
              imageUrl: imageUrl,
              type: 'medal',
              priority: isEquipped ? 40 : 50,
              isEquipped: isEquipped,
            ),
          );
        }
      } catch (e) {
        debugPrint('Error parsing inventory badge row: $e');
      }
    }

    badges.sort((a, b) => a.priority.compareTo(b.priority));
    return badges;
  } catch (e) {
    debugPrint('Error in fetchUserBadges: $e');
    return [];
  }
}

class UserAppRole {
  const UserAppRole({required this.key, required this.title});

  final String key;
  final String title;
}

/// Public application roles for a profile: staff, agency, merchant, seller.
/// Empty when the person is only a regular user.
final userAppRoleTitlesProvider = FutureProvider.autoDispose
    .family<List<UserAppRole>, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      if (userId.isEmpty) return const [];
      try {
        return await fetchUserAppRoles(userId);
      } catch (e) {
        debugPrint('Error in userAppRoleTitlesProvider: $e');
        return const [];
      }
    });

Future<List<String>> fetchUserAppRoleTitles(String userId) async {
  try {
    final roles = await fetchUserAppRoles(userId);
    return roles.map((role) => role.title).toList(growable: false);
  } catch (e) {
    debugPrint('fetchUserAppRoleTitles: $e');
    return const [];
  }
}

Future<List<UserAppRole>> fetchUserAppRoles(String userId) async {
  Future<dynamic> quiet(Future<dynamic> query) async {
    try {
      return await query;
    } catch (e) {
      debugPrint('fetchUserAppRoleTitles: $e');
      return null;
    }
  }

  final results = await Future.wait<dynamic>([
    quiet(
      supabase
          .from('business_staff')
          .select('role')
          .eq('user_id', userId)
          .eq('is_active', true)
          .order('created_at', ascending: false),
    ),
    quiet(
      supabase
          .from('agencies')
          .select('id')
          .eq('owner_id', userId)
          .limit(1)
          .maybeSingle(),
    ),
    quiet(
      supabase
          .from('agency_members')
          .select('role')
          .eq('user_id', userId)
          .limit(1)
          .maybeSingle(),
    ),
    quiet(
      supabase
          .from('users')
          .select('is_reseller, is_merchant')
          .eq('id', userId)
          .maybeSingle(),
    ),
  ]);

  final roles = <UserAppRole>[];
  final seen = <String>{};
  void add(String? key, String? title) {
    final roleKey = key?.trim() ?? '';
    final value = title?.trim() ?? '';
    if (roleKey.isEmpty || value.isEmpty || !seen.add(roleKey)) return;
    roles.add(UserAppRole(key: roleKey, title: value));
  }

  final staffRows = results[0];
  if (staffRows is List) {
    for (final row in staffRows) {
      if (row is! Map) continue;
      final mapped = _staffRole(row['role']?.toString());
      add(mapped?.key, mapped?.title);
    }
  }

  if (results[1] != null) {
    add('agency_owner', 'Agency Owner');
  } else {
    final member = results[2];
    if (member is Map) {
      final role = member['role']?.toString().trim().toLowerCase() ?? '';
      if (role == 'admin') {
        add('agency_admin', 'Agency Admin');
      } else {
        add('host', 'Host');
      }
    }
  }

  final user = results[3];
  if (user is Map) {
    if (user['is_merchant'] == true) add('merchant', 'Merchant');
    if (user['is_reseller'] == true) add('coin_seller', 'Coin Seller');
  }

  return roles;
}

UserAppRole? _staffRole(String? role) {
  switch ((role ?? '').trim().toLowerCase()) {
    case 'super_bd':
    case 'super_admin':
      return const UserAppRole(key: 'super_admin', title: 'Super Admin');
    case 'county_admin':
    case 'bd_admin':
      return const UserAppRole(key: 'county_admin', title: 'County Admin');
    case 'bd':
      return const UserAppRole(key: 'bd', title: 'BD');
    case 'assistant':
      return const UserAppRole(key: 'assistant', title: 'Assistant');
    case 'customer_service':
      return const UserAppRole(key: 'customer_service', title: 'Customer Service');
    default:
      final raw = role?.trim() ?? '';
      if (raw.isEmpty) return null;
      return UserAppRole(key: raw.toLowerCase(), title: raw);
  }
}

final userBadgesProvider = FutureProvider.autoDispose
    .family<List<UserBadgeModel>, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      try {
        final known = SeatWearCache.badgesNow(userId);
        if (known != null) {
          return known.map(UserBadgeModel.fromJson).toList();
        }
        final cachedMaps = HiveCacheService.loadBadges(userId);
        if (cachedMaps != null) {
          SeatWearCache.rememberBadges(userId, cachedMaps);
          return cachedMaps.map(UserBadgeModel.fromJson).toList();
        }
        final remote = await SeatWearCache.badgesFor(userId);
        return remote.map(UserBadgeModel.fromJson).toList();
      } catch (e) {
        debugPrint('Error in userBadgesProvider: $e');
        return [];
      }
    });

Future<Map<String, String?>?> fetchUserEquippedFrame(String userId) async {
  try {
    final inventoryRes = await supabase
        .from('user_inventory')
        .select('shop_items(image_url, svga_url, shop_categories(name))')
        .eq('user_id', userId)
        .eq('is_equipped', true)
        .or(
          'expires_at.is.null,expires_at.gt.${DateTime.now().toIso8601String()}',
        );

    for (var item in inventoryRes as List) {
      final si = item['shop_items'] as Map<String, dynamic>?;
      if (si == null) continue;
      final cat =
          (si['shop_categories']?['name']?.toString().toLowerCase() ?? '')
              .trim();
      // Cover Frame = Hot listing only. Seat/profile rings are Profile photo frame.
      if (cat != 'profile photo frame') continue;
      return {
        'image_url': si['image_url'] as String?,
        'svga_url': si['svga_url'] as String?,
      };
    }

    final coupleRes = await supabase
        .from('couples')
        .select('cp_level')
        .or('user1_id.eq.$userId,user2_id.eq.$userId')
        .maybeSingle();

    if (coupleRes != null) {
      final cpLevel = (coupleRes['cp_level'] as num?)?.toInt() ?? 0;
      if (cpLevel > 0) {
        final cpConfig = await supabase
            .from('cp_level_configs')
            .select('frame_url')
            .eq('level', cpLevel)
            .maybeSingle();
        if (cpConfig?['frame_url'] != null) {
          return {
            'image_url': cpConfig!['frame_url'] as String?,
            'svga_url': null,
          };
        }
      }
    }

    return null;
  } catch (e) {
    debugPrint('Error in fetchUserEquippedFrame: $e');
    return null;
  }
}

final userEquippedFrameProvider = FutureProvider.autoDispose
    .family<Map<String, String?>?, String>((ref, userId) async {
      cacheFamilyEntry(ref);
      final known = SeatWearCache.frameNow(userId);
      if (known.known) return known.frame;
      final cached = HiveCacheService.loadEquippedFrame(userId);
      if (cached != null) {
        return SeatWearCache.rememberHiveFrame(userId, cached);
      }
      return SeatWearCache.frameFor(userId);
    });
