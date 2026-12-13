import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/util/gift_media.dart';
import 'package:sk_live/core/util/media_url_util.dart';

class LuckyComboStripUrls {
  const LuckyComboStripUrls({
    this.lucky = '',
    this.luckyPro = '',
    this.tapLucky = '',
    this.tapLuckyPro = '',
  });

  final String lucky;
  final String luckyPro;
  final String tapLucky;
  final String tapLuckyPro;

  String winForVariant({required bool isLuckyPro}) {
    if (isLuckyPro && luckyPro.isNotEmpty) return luckyPro;
    return lucky;
  }

  String tapForVariant({required bool isLuckyPro}) {
    if (isLuckyPro && tapLuckyPro.isNotEmpty) return tapLuckyPro;
    return tapLucky;
  }
}

class LuckyComboStripStore {
  LuckyComboStripStore._();

  static const _ttl = Duration(minutes: 10);
  static LuckyComboStripUrls _cached = const LuckyComboStripUrls();
  static DateTime? _fetchedAt;
  static Future<LuckyComboStripUrls>? _inFlight;

  static LuckyComboStripUrls peek() => _cached;

  static Future<LuckyComboStripUrls> load({bool force = false}) async {
    final now = DateTime.now();
    final fresh =
        _fetchedAt != null && now.difference(_fetchedAt!) < _ttl && !force;
    if (fresh) return _cached;
    final existing = _inFlight;
    if (existing != null && !force) return existing;
    final future = _fetch();
    _inFlight = future;
    try {
      final urls = await future;
      _cached = urls;
      _fetchedAt = DateTime.now();
      if (urls.lucky.isNotEmpty) GiftMedia.load(urls.lucky);
      if (urls.luckyPro.isNotEmpty) GiftMedia.load(urls.luckyPro);
      if (urls.tapLucky.isNotEmpty) GiftMedia.load(urls.tapLucky);
      if (urls.tapLuckyPro.isNotEmpty) GiftMedia.load(urls.tapLuckyPro);
      return urls;
    } finally {
      if (identical(_inFlight, future)) _inFlight = null;
    }
  }

  static String _clean(Object? raw) {
    final v = raw?.toString().trim() ?? '';
    if (v.isEmpty) return '';
    if (!(v.startsWith('http://') || v.startsWith('https://'))) return '';
    return MediaUrlUtil.nullableMediaUrl(v) ?? v;
  }

  static Future<LuckyComboStripUrls> _fetch() async {
    try {
      final rows = await Supabase.instance.client
          .from('system_settings')
          .select('key, value')
          .inFilter('key', [
            'lucky_combo_strip_url',
            'lucky_pro_combo_strip_url',
            'lucky_combo_tap_strip_url',
            'lucky_pro_combo_tap_strip_url',
          ]);
      var lucky = '';
      var pro = '';
      var tapLucky = '';
      var tapPro = '';
      for (final row in rows as List) {
        final map = Map<String, dynamic>.from(row as Map);
        final key = map['key']?.toString();
        final value = _clean(map['value']);
        if (key == 'lucky_combo_strip_url') lucky = value;
        if (key == 'lucky_pro_combo_strip_url') pro = value;
        if (key == 'lucky_combo_tap_strip_url') tapLucky = value;
        if (key == 'lucky_pro_combo_tap_strip_url') tapPro = value;
      }
      return LuckyComboStripUrls(
        lucky: lucky,
        luckyPro: pro,
        tapLucky: tapLucky,
        tapLuckyPro: tapPro,
      );
    } catch (_) {
      return _cached;
    }
  }
}

final luckyComboStripProvider = FutureProvider<LuckyComboStripUrls>((
  ref,
) async {
  ref.keepAlive();
  return LuckyComboStripStore.load();
});
