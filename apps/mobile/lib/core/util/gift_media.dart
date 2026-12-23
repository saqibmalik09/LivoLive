import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sk_live/core/util/app_image_cache.dart';
import 'package:sk_live/core/util/gift_video_cache.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/svga_cache.dart';

/// The players a gift animation can need. Every format lives in the
/// `svga_url` column; the dashboard accepts any of them.
enum GiftMediaKind { none, svga, video, image, lottie }

/// One place that knows how to detect, download and warm a gift animation
/// in any supported format, so every send path treats them the same.
///
/// SVGA and video keep their own caches ([SvgaCache], [GiftVideoCache]).
/// Animated images (GIF, WebP, APNG) and Lottie JSON go through the app's
/// image disk cache, which the image player reads from directly.
class GiftMedia {
  GiftMedia._();

  static const _imageExts = ['.gif', '.webp', '.apng', '.png', '.jpg', '.jpeg'];

  static GiftMediaKind kindOf(String? url) {
    final raw = url?.trim() ?? '';
    if (raw.isEmpty) return GiftMediaKind.none;
    if (MediaUrlUtil.isVideoUrl(raw)) return GiftMediaKind.video;
    String path;
    try {
      path = Uri.parse(raw).path.toLowerCase();
    } catch (_) {
      path = raw.toLowerCase();
    }
    if (path.endsWith('.json')) return GiftMediaKind.lottie;
    if (path.endsWith('.svg')) return GiftMediaKind.image;
    for (final ext in _imageExts) {
      if (path.endsWith(ext)) return GiftMediaKind.image;
    }
    // `.svga`, and legacy uploads stored without an extension.
    return GiftMediaKind.svga;
  }

  static String _key(String url) => MediaUrlUtil.cdnFetchUrl(url.trim());

  static final Map<String, File> _files = <String, File>{};
  static final Map<String, Future<File>> _inFlight = <String, Future<File>>{};
  static final Map<String, int> _lengthMs = <String, int>{};

  /// The downloaded file for an image or Lottie animation, if it is ready.
  static File? readyFile(String url) => _files[_key(url)];

  /// Playable without a network wait.
  static bool isReady(String url) {
    switch (kindOf(url)) {
      case GiftMediaKind.none:
        return true;
      case GiftMediaKind.svga:
        return SvgaCache.isInMemory(url);
      case GiftMediaKind.video:
        return GiftVideoCache.isReady(url);
      case GiftMediaKind.image:
      case GiftMediaKind.lottie:
        return _files.containsKey(_key(url));
    }
  }

  /// Downloads (and for SVGA, decodes) the animation. Concurrent calls for
  /// one file share a single download.
  static Future<void> load(String url) {
    switch (kindOf(url)) {
      case GiftMediaKind.none:
        return Future<void>.value();
      case GiftMediaKind.svga:
        return SvgaCache.load(url);
      case GiftMediaKind.video:
        return GiftVideoCache.file(url);
      case GiftMediaKind.image:
      case GiftMediaKind.lottie:
        return _file(url);
    }
  }

  static Future<File> _file(String url) {
    final key = _key(url);
    final done = _files[key];
    if (done != null) return Future<File>.value(done);
    final pending = _inFlight[key];
    if (pending != null) return pending;
    final future = _download(key).then((file) {
      _files[key] = file;
      return file;
    }).whenComplete(() => _inFlight.remove(key));
    _inFlight[key] = future;
    return future;
  }

  static Future<File> _download(String url) async {
    try {
      return await AppImageCache.manager.getSingleFile(url);
    } catch (e) {
      final fallback = MediaUrlUtil.storageOriginUrl(url);
      if (fallback == null || fallback == url) rethrow;
      debugPrint('[gift_fx] CDN miss, storage fallback $url: $e');
      return AppImageCache.manager.getSingleFile(fallback);
    }
  }

  /// The animation's own length in ms, once something has played or decoded
  /// it; null when it is not known yet.
  static int? lengthMs(String url) {
    switch (kindOf(url)) {
      case GiftMediaKind.svga:
        final params = SvgaCache.peek(url)?.params;
        final fps = params?.fps ?? 0;
        final frames = params?.frames ?? 0;
        if (fps <= 0 || frames <= 0) return null;
        return (frames * 1000 / fps).round();
      case GiftMediaKind.video:
        return GiftVideoCache.durationMs(url);
      case GiftMediaKind.lottie:
        return _lengthMs[_key(url)];
      case GiftMediaKind.image:
      case GiftMediaKind.none:
        return null;
    }
  }

  static void rememberLength(String url, Duration length) {
    if (length.inMilliseconds > 0) {
      _lengthMs[_key(url)] = length.inMilliseconds;
    }
  }

  /// Puts every animation on disk ahead of its first send, quietly.
  static Future<void> warm(Iterable<String> urls, {int limit = 1000}) async {
    final svgas = <String>[];
    final videos = <String>[];
    final files = <String>[];
    for (final raw in urls) {
      final url = raw.trim();
      switch (kindOf(url)) {
        case GiftMediaKind.none:
          break;
        case GiftMediaKind.svga:
          svgas.add(url);
        case GiftMediaKind.video:
          videos.add(url);
        case GiftMediaKind.image:
        case GiftMediaKind.lottie:
          files.add(url);
      }
    }
    debugPrint(
      '[gift_fx] warm start svga=${svgas.length} video=${videos.length} '
      'image/lottie=${files.length}',
    );
    await Future.wait([
      if (svgas.isNotEmpty) SvgaCache.warmDisk(svgas, limit: limit),
      if (videos.isNotEmpty) GiftVideoCache.prefetch(videos, limit: limit),
      if (files.isNotEmpty) _warmFiles(files.take(limit).toList()),
    ]);
  }

  static Future<void> _warmFiles(List<String> urls) async {
    const batch = 2;
    for (var i = 0; i < urls.length; i += batch) {
      await Future.wait(
        urls.skip(i).take(batch).map(
          (url) => _file(url).then<void>((_) {}, onError: (Object e) {
            debugPrint('[gift_fx] warm skipped $url: $e');
          }),
        ),
      );
    }
  }

  /// Fetches one animation now (gift picked in the sheet, `gift:warm` from
  /// the gateway). Failures are ignored.
  static void prefetch(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    switch (kindOf(trimmed)) {
      case GiftMediaKind.none:
        return;
      case GiftMediaKind.svga:
        unawaited(SvgaCache.preload([trimmed]));
      case GiftMediaKind.video:
        unawaited(GiftVideoCache.prefetch([trimmed], limit: 1));
      case GiftMediaKind.image:
      case GiftMediaKind.lottie:
        unawaited(_file(trimmed).then<void>((_) {}, onError: (Object _) {}));
    }
  }
}
