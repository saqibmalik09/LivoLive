import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/svga_cache.dart';

class LuckyGiftCountSvga {
  final String id;
  final int giftCount;
  final String label;
  final String mediaUrl;
  final String appliesTo;

  const LuckyGiftCountSvga({
    required this.id,
    required this.giftCount,
    required this.label,
    required this.mediaUrl,
    required this.appliesTo,
  });

  factory LuckyGiftCountSvga.fromJson(Map<String, dynamic> json) {
    return LuckyGiftCountSvga(
      id: json['id']?.toString() ?? '',
      giftCount: (json['gift_count'] as num?)?.toInt() ?? 0,
      label: json['label']?.toString() ?? '',
      mediaUrl:
          MediaUrlUtil.nullableMediaUrl(json['media_url']?.toString()) ??
          json['media_url']?.toString() ??
          '',
      appliesTo: json['applies_to']?.toString() ?? 'both',
    );
  }

  bool appliesFor(String variant) {
    if (appliesTo == 'both') return true;
    return appliesTo == variant;
  }
}

final luckyGiftCountSvgasProvider =
    FutureProvider<List<LuckyGiftCountSvga>>((ref) async {
      try {
        final rows = await Supabase.instance.client
            .from('lucky_gift_count_svgas')
            .select('id, gift_count, label, media_url, applies_to')
            .eq('is_enabled', true)
            .order('gift_count');

        final ready = (rows as List)
            .map(
              (e) => LuckyGiftCountSvga.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .where((e) => e.mediaUrl.isNotEmpty && e.giftCount > 0)
            .toList();
        unawaited(
          SvgaCache.preload(
            ready
                .map((e) => e.mediaUrl)
                .where(MediaUrlUtil.isSvgaUrl),
          ),
        );
        return ready;
      } catch (_) {
        return const [];
      }
    });

/// Highest configured win-count milestone that [previousCount] < n <= [currentCount].
/// Counts are Lucky / Lucky Pro backup wins in this room, not send combo.
LuckyGiftCountSvga? resolveLuckyGiftCountReached({
  required List<LuckyGiftCountSvga> assets,
  required int previousCount,
  required int currentCount,
  required String variant,
}) {
  if (currentCount <= 0 || assets.isEmpty) return null;
  LuckyGiftCountSvga? best;
  for (final a in assets) {
    if (!a.appliesFor(variant)) continue;
    if (a.giftCount <= previousCount || a.giftCount > currentCount) continue;
    if (best == null || a.giftCount > best.giftCount) {
      best = a;
    } else if (a.giftCount == best.giftCount && a.appliesTo == variant) {
      best = a;
    }
  }
  return best;
}

/// One backup win can cross a variant milestone and a "both" milestone.
/// The highest count plays; a tie keeps the variant-specific asset.
LuckyGiftCountSvga? resolveLuckyBackupWinCountReached({
  required List<LuckyGiftCountSvga> assets,
  required String variant,
  required int previousVariantCount,
  required int currentVariantCount,
  required int previousBothCount,
  required int currentBothCount,
}) {
  final variantHit = resolveLuckyGiftCountReached(
    assets: assets,
    previousCount: previousVariantCount,
    currentCount: currentVariantCount,
    variant: variant,
  );
  final bothHit = resolveLuckyGiftCountReached(
    assets: assets,
    previousCount: previousBothCount,
    currentCount: currentBothCount,
    variant: 'both',
  );
  if (variantHit == null) return bothHit;
  if (bothHit == null) return variantHit;
  if (bothHit.giftCount > variantHit.giftCount) return bothHit;
  return variantHit;
}
