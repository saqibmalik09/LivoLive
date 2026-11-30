import 'package:sk_live/core/util/media_url_util.dart';

/// How long each gift holds in the centre of the room before it flies to the
/// receivers, as set per gift on the dashboard ("Show for (seconds)").
///
/// Keyed by the gift's media URLs because every send path (gift sheet, repeat
/// button, chat sheet, socket echo, postgres insert) already carries those,
/// while only some of them carry the gift id.
class GiftShowDuration {
  GiftShowDuration._();

  static const int defaultMs = 5000;

  /// Used when a gift is set to 0 ("the animation's own length") but has no
  /// SVGA to take a length from.
  static const int stillImageMs = 3000;

  static const int maxMs = 60000;
  static const int _maxEntries = 500;

  static final Map<String, int> _byMedia = <String, int>{};

  /// One key per file. The catalog stores URLs with the storage host
  /// rewritten (and icons through the image-render path), while socket
  /// echoes and database rows carry the raw column value, so exact-string
  /// keys missed each other and the dashboard time fell back to the default.
  static String _key(String? raw) {
    var url = raw?.trim() ?? '';
    if (url.isEmpty) return '';
    url = SupabaseImageTransform.rewriteStorageHost(url);
    final cut = url.indexOf(RegExp(r'[?#]'));
    if (cut >= 0) url = url.substring(0, cut);
    return url.replaceFirst(
      '/storage/v1/render/image/public/',
      '/storage/v1/object/public/',
    );
  }

  static void remember({String? svgaUrl, String? iconUrl, Object? ms}) {
    final num? parsed = ms is num ? ms : num.tryParse(ms?.toString() ?? '');
    if (parsed == null) return;
    final value = parsed.toInt().clamp(0, maxMs);
    for (final raw in [svgaUrl, iconUrl]) {
      final key = _key(raw);
      if (key.isEmpty) continue;
      _byMedia.remove(key);
      _byMedia[key] = value;
    }
    while (_byMedia.length > _maxEntries) {
      _byMedia.remove(_byMedia.keys.first);
    }
  }

  /// The configured hold in ms; 0 means the animation's own length. Gifts
  /// nobody configured get [defaultMs].
  static int lookup({String svgaUrl = '', String iconUrl = ''}) {
    for (final raw in [svgaUrl, iconUrl]) {
      final key = _key(raw);
      if (key.isEmpty) continue;
      final hit = _byMedia[key];
      if (hit != null) return hit;
    }
    return defaultMs;
  }
}
