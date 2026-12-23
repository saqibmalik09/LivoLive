import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:sk_live/core/util/app_image_cache.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/room_cover_cache.dart';

class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.alignment = Alignment.center,
    this.color,
    this.colorBlendMode,
    this.filterQuality = FilterQuality.low,
    this.memCacheWidth,
    this.memCacheHeight,
    this.maxWidthDiskCache,
    this.maxHeightDiskCache,
    this.fadeInDuration = const Duration(milliseconds: 200),
    this.fadeOutDuration = const Duration(milliseconds: 200),
    this.placeholderFadeInDuration = Duration.zero,
    this.placeholder,
    this.progressIndicatorBuilder,
    this.errorWidget,
    this.cacheKey,
    this.gaplessPlayback = false,
    this.enableTransform = true,
    this.transformWidth = 600,
    this.transformHeight,
    this.transformQuality = 85,
    this.transformResize = 'cover',
  });

  final String imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Alignment alignment;
  final Color? color;
  final BlendMode? colorBlendMode;
  final FilterQuality filterQuality;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final int? maxWidthDiskCache;
  final int? maxHeightDiskCache;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final Duration placeholderFadeInDuration;
  final Widget Function(BuildContext, String)? placeholder;
  final ProgressIndicatorBuilder? progressIndicatorBuilder;
  final Widget Function(BuildContext, String, dynamic)? errorWidget;

  final String? cacheKey;

  /// Keeps the decoded frame when this image is rebuilt.
  ///
  /// This cached_network_image version has no gaplessPlayback argument; it
  /// maps the flag to [CachedNetworkImage.useOldImageOnUrlChange]. When the
  /// bitmap is already in the memory cache, the placeholder is skipped.
  final bool gaplessPlayback;

  final bool enableTransform;

  final int transformWidth;

  final int? transformHeight;

  final int transformQuality;

  final String transformResize;

  @override
  Widget build(BuildContext context) {
    final source = imageUrl.trim();
    final rewritten = MediaUrlUtil.publicAssetUrl(source);
    // Animated GIFs break when resized / transformed to WebP — keep original.
    final isGif = MediaUrlUtil.isGifUrl(rewritten);
    final useTransform = enableTransform && !isGif;
    final cacheW = isGif ? null : memCacheWidth;
    final cacheH = isGif ? null : memCacheHeight;
    final diskW = isGif ? null : maxWidthDiskCache;
    final diskH = isGif ? null : maxHeightDiskCache;
    // Spaces/CDN URLs have no /render/image path, so this keeps the CDN file.
    // Leftover storage URLs still resize on the API.
    final transformed = useTransform
        ? (SupabaseImageTransform.url(
                rewritten,
                width: transformWidth,
                height: transformHeight,
                resize: transformResize,
                quality: transformQuality,
              ) ??
              rewritten)
        : rewritten;
    final fallbackUrl = transformed == source
        ? rewritten
        : SupabaseImageTransform.originFallbackUrl(
            source,
            width: transformWidth,
            height: transformHeight,
            resize: transformResize,
            quality: transformQuality,
          );

    if (gaplessPlayback) {
      final provider = _decodedProvider(
        transformed,
        cacheKey: cacheKey,
        memCacheWidth: cacheW,
        memCacheHeight: cacheH,
        maxWidthDiskCache: diskW,
        maxHeightDiskCache: diskH,
      );
      return Image(
        image: provider,
        fit: fit,
        width: width,
        height: height,
        alignment: alignment,
        color: color,
        colorBlendMode: colorBlendMode,
        filterQuality: filterQuality,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) {
          if (fallbackUrl.isNotEmpty && fallbackUrl != transformed) {
            return CachedNetworkImage(
              cacheManager: AppImageCache.manager,
              imageUrl: fallbackUrl,
              fit: fit,
              width: width,
              height: height,
              alignment: alignment,
              color: color,
              colorBlendMode: colorBlendMode,
              filterQuality: filterQuality,
              memCacheWidth: cacheW,
              memCacheHeight: cacheH,
              maxWidthDiskCache: diskW,
              maxHeightDiskCache: diskH,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              useOldImageOnUrlChange: true,
              placeholder: placeholder,
              progressIndicatorBuilder: progressIndicatorBuilder,
              errorWidget: errorWidget ?? (c, u, e) => const SizedBox.shrink(),
            );
          }
          return errorWidget?.call(context, transformed, error) ??
              const SizedBox.shrink();
        },
      );
    }

    Widget Function(BuildContext, String, dynamic)? onError = errorWidget;
    if (fallbackUrl.isNotEmpty && fallbackUrl != transformed) {
      final fallbackError = errorWidget;
      onError = (context, url, error) => CachedNetworkImage(
        cacheManager: AppImageCache.manager,
        imageUrl: fallbackUrl,
        fit: fit,
        width: width,
        height: height,
        alignment: alignment,
        color: color,
        colorBlendMode: colorBlendMode,
        filterQuality: filterQuality,
        memCacheWidth: cacheW,
        memCacheHeight: cacheH,
        maxWidthDiskCache: diskW,
        maxHeightDiskCache: diskH,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: placeholder,
        progressIndicatorBuilder: progressIndicatorBuilder,
        errorWidget: fallbackError ?? (c, u, e) => const SizedBox.shrink(),
      );
    }

    return CachedNetworkImage(
      cacheManager: AppImageCache.manager,
      imageUrl: transformed,
      cacheKey: cacheKey,
      fit: fit,
      width: width,
      height: height,
      alignment: alignment,
      color: color,
      colorBlendMode: colorBlendMode,
      filterQuality: filterQuality,
      memCacheWidth: cacheW,
      memCacheHeight: cacheH,
      maxWidthDiskCache: diskW,
      maxHeightDiskCache: diskH,
      fadeInDuration: fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      placeholderFadeInDuration: placeholderFadeInDuration,
      placeholder: placeholder,
      progressIndicatorBuilder: progressIndicatorBuilder,
      errorWidget: onError,
    );
  }
}

/// One discovery page (24) plus the next page (16), with a little slack.
/// Holding listeners stops cached_network_image from re-decoding a cover
/// when its cell is recycled, which is the blurry preview on scroll-back.
const int _roomCoverRetainLimit = 48;

class _RetainedCover {
  _RetainedCover(this.stream, this.listener);

  final ImageStream stream;
  final ImageStreamListener listener;
}

final Map<String, _RetainedCover> _retainedRoomCovers = {};

ImageProvider<Object> _decodedProvider(
  String url, {
  String? cacheKey,
  int? memCacheWidth,
  int? memCacheHeight,
  int? maxWidthDiskCache,
  int? maxHeightDiskCache,
}) {
  final ImageProvider<Object> provider = CachedNetworkImageProvider(
    url,
    cacheManager: AppImageCache.manager,
    cacheKey: cacheKey,
    maxWidth: maxWidthDiskCache,
    maxHeight: maxHeightDiskCache,
  );
  if (memCacheWidth == null && memCacheHeight == null) return provider;
  return ResizeImage(provider, width: memCacheWidth, height: memCacheHeight);
}

/// Decoded room cover at [cacheWidth]. Same key the discovery card paints.
ImageProvider<Object> roomCoverImageProvider(String imageUrl, int cacheWidth) {
  final url = roomCoverCacheKey(imageUrl, cacheWidth);
  final isGif = MediaUrlUtil.isGifUrl(imageUrl) || MediaUrlUtil.isGifUrl(url);
  return _decodedProvider(
    url,
    cacheKey: url,
    // ResizeImage freezes GIF animation — keep full frames for covers.
    memCacheWidth: isGif ? null : cacheWidth,
    memCacheHeight: isGif ? null : cacheWidth,
  );
}

/// Keeps [imageUrl] decoded until newer covers push it out of the window.
void retainRoomCover(String imageUrl, int cacheWidth) {
  final trimmed = imageUrl.trim();
  if (trimmed.isEmpty || cacheWidth <= 0) return;
  final key = roomCoverCacheKey(trimmed, cacheWidth);
  final existing = _retainedRoomCovers.remove(key);
  if (existing != null) {
    _retainedRoomCovers[key] = existing;
    return;
  }
  final stream = roomCoverImageProvider(
    trimmed,
    cacheWidth,
  ).resolve(const ImageConfiguration());
  final listener = ImageStreamListener((info, _) {
    info.dispose();
  }, onError: (_, _) {});
  stream.addListener(listener);
  _retainedRoomCovers[key] = _RetainedCover(stream, listener);
  while (_retainedRoomCovers.length > _roomCoverRetainLimit) {
    final oldest = _retainedRoomCovers.keys.first;
    final removed = _retainedRoomCovers.remove(oldest);
    if (removed == null) break;
    removed.stream.removeListener(removed.listener);
  }
}

/// Slides a group (e.g. one banner placement) keeps decoded at most.
const int _groupRetainLimit = 10;

final Map<String, List<_RetainedCover>> _retainedGroups = {};
final Map<String, String> _retainedGroupSignatures = {};

/// Keeps every image of [group] decoded in the memory cache while the group
/// lists it, using the same provider [AppNetworkImage] paints with
/// `gaplessPlayback: true`. A live room decodes enough art to evict a banner;
/// pinned, coming back paints it on the first frame instead of a placeholder.
/// Replacing a group releases what it no longer lists. Same list = no work.
void retainImageGroup(
  String group,
  List<String> imageUrls, {
  required int transformWidth,
  int? transformHeight,
  int? memCacheWidth,
  int? memCacheHeight,
}) {
  final urls = imageUrls
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .take(_groupRetainLimit)
      .toList(growable: false);
  final signature =
      '$transformWidth:$transformHeight:$memCacheWidth:$memCacheHeight:${urls.join('|')}';
  if (_retainedGroupSignatures[group] == signature) return;
  _retainedGroupSignatures[group] = signature;

  final next = <_RetainedCover>[];
  for (final raw in urls) {
    final rewritten = MediaUrlUtil.publicAssetUrl(raw);
    // Same GIF rule as AppNetworkImage: transform / ResizeImage freezes frames.
    final isGif = MediaUrlUtil.isGifUrl(rewritten);
    final transformed = isGif
        ? rewritten
        : (SupabaseImageTransform.url(
                rewritten,
                width: transformWidth,
                height: transformHeight,
              ) ??
              rewritten);
    final stream = _decodedProvider(
      transformed,
      memCacheWidth: isGif ? null : memCacheWidth,
      memCacheHeight: isGif ? null : memCacheHeight,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      info.dispose();
    }, onError: (_, _) {});
    stream.addListener(listener);
    next.add(_RetainedCover(stream, listener));
  }
  // New listeners attach before old ones detach, so a slide kept across
  // the update never drops to zero listeners (and out of the live cache).
  final previous = _retainedGroups[group];
  _retainedGroups[group] = next;
  if (previous != null) {
    for (final r in previous) {
      r.stream.removeListener(r.listener);
    }
  }
}

CachedNetworkImageProvider AppNetworkImageProvider(
  String imageUrl, {
  int transformWidth = 600,
  int? transformHeight,
  int transformQuality = 85,
  String transformResize = 'cover',
  int? maxWidth,
  int? maxHeight,
}) {
  final rewritten = MediaUrlUtil.publicAssetUrl(imageUrl.trim());
  final isGif = MediaUrlUtil.isGifUrl(rewritten);
  final url = isGif
      ? rewritten
      : (SupabaseImageTransform.url(
              rewritten,
              width: transformWidth,
              height: transformHeight,
              resize: transformResize,
              quality: transformQuality,
            ) ??
            rewritten);
  return CachedNetworkImageProvider(
    url,
    cacheManager: AppImageCache.manager,
    // Disk resize flattens a GIF to its first frame.
    maxWidth: isGif ? null : maxWidth,
    maxHeight: isGif ? null : maxHeight,
  );
}
