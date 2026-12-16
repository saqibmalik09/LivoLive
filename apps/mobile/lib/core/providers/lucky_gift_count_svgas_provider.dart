import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/util/media_url_util.dart';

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

        return (rows as List)
            .map(
              (e) => LuckyGiftCountSvga.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .where((e) => e.mediaUrl.isNotEmpty && e.giftCount > 0)
            .toList();
      } catch (_) {
        return const [];
      }
    });

/// Highest configured win-count milestone that [previousCount] < n <= [currentCount].
/// [currentCount] is the sender's Nth lucky backup win in this room session.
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
