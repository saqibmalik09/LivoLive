import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/util/media_url_util.dart';

/// Dashboard default live-room background (`system_settings.default_room_background_url`).
/// Cached with singleflight so room joins do not hammer the API.
class DefaultRoomBackgroundStore {
  DefaultRoomBackgroundStore._();

  static const _ttl = Duration(minutes: 10);
  static const settingKey = 'default_room_background_url';

  static String _cached = '';
  static DateTime? _fetchedAt;
  static Future<String>? _inFlight;

  /// Last known value without awaiting a network round-trip (may be empty).
  static String peek() => _cached;

  static Future<String> load({bool force = false}) async {
    final now = DateTime.now();
    final fresh =
        _fetchedAt != null && now.difference(_fetchedAt!) < _ttl && !force;
    if (fresh) return _cached;

    final existing = _inFlight;
    if (existing != null && !force) return existing;

    final future = _fetch();
    _inFlight = future;
    try {
      final url = await future;
      _cached = url;
      _fetchedAt = DateTime.now();
      return url;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  static Future<String> _fetch() async {
    try {
      final row = await Supabase.instance.client
          .from('system_settings')
          .select('value')
          .eq('key', settingKey)
          .maybeSingle();
      final raw = row?['value']?.toString().trim() ?? '';
      if (raw.isEmpty) return '';
      if (!(raw.startsWith('http://') || raw.startsWith('https://'))) {
        return '';
      }
      return MediaUrlUtil.nullableMediaUrl(raw) ?? raw;
    } catch (_) {
      return _cached;
    }
  }
}

final defaultRoomBackgroundUrlProvider = FutureProvider<String>((ref) async {
  ref.keepAlive();
  return DefaultRoomBackgroundStore.load();
});
