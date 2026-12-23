import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

class GlobalFlyingMessageConfig {
  const GlobalFlyingMessageConfig({
    required this.enabled,
    required this.imageUrl,
    required this.svgaUrl,
    required this.priceCoins,
    required this.maxChars,
  });

  final bool enabled;
  final String imageUrl;
  final String svgaUrl;
  final int priceCoins;
  final int maxChars;

  bool get canSend =>
      enabled && (imageUrl.trim().isNotEmpty || svgaUrl.trim().isNotEmpty);

  static const empty = GlobalFlyingMessageConfig(
    enabled: false,
    imageUrl: '',
    svgaUrl: '',
    priceCoins: 1000,
    maxChars: 80,
  );
}

/// Dashboard banner config. Cached so opening chat does not hit settings every time.
class GlobalFlyingMessageStore {
  GlobalFlyingMessageStore._();

  static const settingKey = 'global_flying_message';
  static const _ttl = Duration(minutes: 2);

  static GlobalFlyingMessageConfig _cached = GlobalFlyingMessageConfig.empty;
  static DateTime? _fetchedAt;
  static Future<GlobalFlyingMessageConfig>? _inFlight;

  static GlobalFlyingMessageConfig peek() => _cached;

  static Future<GlobalFlyingMessageConfig> load({bool force = false}) async {
    final now = DateTime.now();
    final fresh =
        _fetchedAt != null && now.difference(_fetchedAt!) < _ttl && !force;
    if (fresh) return _cached;
    final existing = _inFlight;
    if (existing != null && !force) return existing;
    final future = _fetch();
    _inFlight = future;
    try {
      final cfg = await future;
      _cached = cfg;
      _fetchedAt = DateTime.now();
      return cfg;
    } finally {
      if (identical(_inFlight, future)) _inFlight = null;
    }
  }

  static Future<GlobalFlyingMessageConfig> _fetch() async {
    try {
      final row = await Supabase.instance.client
          .from('system_settings')
          .select('value')
          .eq('key', settingKey)
          .maybeSingle();
      return parse(row?['value']);
    } catch (_) {
      return _cached;
    }
  }

  static GlobalFlyingMessageConfig parse(Object? raw) {
    Map<String, dynamic> map = {};
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        Object? decoded = jsonDecode(raw);
        if (decoded is String && decoded.trim().isNotEmpty) {
          decoded = jsonDecode(decoded);
        }
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    final price = int.tryParse('${map['price_coins'] ?? ''}') ?? 1000;
    final maxChars = int.tryParse('${map['max_chars'] ?? ''}') ?? 80;
    return GlobalFlyingMessageConfig(
      enabled: map['enabled'] == true || map['enabled']?.toString() == 'true',
      imageUrl: map['image_url']?.toString().trim() ?? '',
      svgaUrl: map['svga_url']?.toString().trim() ?? '',
      priceCoins: price < 0 ? 0 : price,
      maxChars: maxChars.clamp(1, 120),
    );
  }
}
