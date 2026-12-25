import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/provider_cache.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RoleTagAsset {
  const RoleTagAsset({
    required this.roleKey,
    required this.imageUrl,
    required this.svgaUrl,
  });

  final String roleKey;
  final String imageUrl;
  final String svgaUrl;

  bool get hasArt => imageUrl.isNotEmpty || svgaUrl.isNotEmpty;
}

/// Dashboard role-tag art, keyed by role. One catalog read for every profile.
final roleTagAssetsProvider =
    FutureProvider.autoDispose<Map<String, RoleTagAsset>>((ref) async {
      cacheFamilyEntry(ref, ttl: const Duration(minutes: 2));
      try {
        final rows = await Supabase.instance.client
            .from('role_tag_assets')
            .select('role_key, image_url, svga_url');
        final map = <String, RoleTagAsset>{};
        for (final row in rows as List) {
          if (row is! Map) continue;
          final key = row['role_key']?.toString().trim() ?? '';
          if (key.isEmpty) continue;
          map[key] = RoleTagAsset(
            roleKey: key,
            imageUrl: row['image_url']?.toString().trim() ?? '',
            svgaUrl: row['svga_url']?.toString().trim() ?? '',
          );
        }
        return map;
      } catch (e) {
        debugPrint('roleTagAssetsProvider: $e');
        return const {};
      }
    });
