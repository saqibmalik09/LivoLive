import 'dart:async';
import 'dart:collection';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/providers/default_room_background_provider.dart';
import 'package:sk_live/core/util/app_image_cache.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

class RoomAssets {
  RoomAssets._();

  static const defaultBackground = 'assets/room/room-default-bg.webp';
}

/// Opaque room color painted before a theme image decodes.
const Color roomBackdropColor = Color(0xFF1A0A2E);

class RoomDefaultBackground extends StatelessWidget {
  const RoomDefaultBackground({
    super.key,
    this.fit = BoxFit.cover,
    this.darkenAlpha = 0.45,
  });

  final BoxFit fit;
  final double darkenAlpha;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: roomBackdropColor),
        Image.asset(
          RoomAssets.defaultBackground,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => const _FallbackRoomGradient(),
        ),
        if (darkenAlpha > 0)
          ColoredBox(color: Colors.black.withValues(alpha: darkenAlpha)),
      ],
    );
  }
}

class _FallbackRoomGradient extends StatelessWidget {
  const _FallbackRoomGradient();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2D1B4E), Color(0xFF1A0A2E)],
        ),
      ),
    );
  }
}

/// Host [roomBackgroundUrl] → dashboard default → bundled asset.
class EffectiveRoomBackground extends ConsumerWidget {
  const EffectiveRoomBackground({
    super.key,
    this.roomBackgroundUrl,
    this.fit = BoxFit.cover,
    this.darkenAlpha = 0.6,
  });

  final String? roomBackgroundUrl;
  final BoxFit fit;
  final double darkenAlpha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = roomBackgroundUrl?.trim() ?? '';
    if (host.isNotEmpty) {
      // Disk warm is once-per-URL; safe to call from build.
      warmRoomBackgroundToDisk(context, host);
      return RoomBackgroundMedia(
        url: host,
        fit: fit,
        darkenAlpha: darkenAlpha,
      );
    }

    final asyncDefault = ref.watch(defaultRoomBackgroundUrlProvider);
    final dashboard =
        (asyncDefault.valueOrNull ?? DefaultRoomBackgroundStore.peek()).trim();
    if (dashboard.isNotEmpty) {
      warmRoomBackgroundToDisk(context, dashboard);
      return RoomBackgroundMedia(
        url: dashboard,
        fit: fit,
        darkenAlpha: darkenAlpha,
      );
    }

    return RoomDefaultBackground(fit: fit, darkenAlpha: darkenAlpha);
  }
}

class RoomBackgroundMedia extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double darkenAlpha;

  const RoomBackgroundMedia({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.darkenAlpha = 0.6,
  });

  @override
  Widget build(BuildContext context) {
    final decodePx = roomBackgroundCachePx(context);
    // The room background was the one image in the app loaded at its source
    // resolution: a host can upload a 6000px photo, and the full multi-MB file
    // was downloaded on every room entry. memCacheWidth below only bounds the
    // decode, not the transfer. Asking Supabase to render it at the width we
    // are about to decode to turns that into a webp of a few hundred KB.
    final imageUrl = _roomBackgroundImageUrl(url, decodePx);
    final Widget media;
    if (MediaUrlUtil.isSvgaUrl(url)) {
      media = RaveSVGAPlayer(
        resUrl: MediaUrlUtil.cdnFetchUrl(url),
        fit: fit,
        repeat: true,
      );
    } else if (MediaUrlUtil.isSvgUrl(url)) {
      media = SvgPicture.network(
        MediaUrlUtil.nullableMediaUrl(url) ?? url,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        placeholderBuilder: (_) => const ColoredBox(color: roomBackdropColor),
      );
    } else {
      final fallback = MediaUrlUtil.storageOriginUrl(url);
      media = CachedNetworkImage(
        cacheManager: AppImageCache.manager,
        imageUrl: imageUrl,
        fit: fit,
        fadeInDuration: Duration.zero,
        // Default fade-out is 1s and sits on top of the image.
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => const ColoredBox(color: roomBackdropColor),
        // Fills the room screen, so bound the decode to the actual
        // device size instead of the source image's full resolution —
        // this still background is the first thing painted on room
        // entry, before any seat/frame content arrives.
        memCacheWidth: decodePx,
        errorWidget: (_, _, _) {
          if (fallback == null || fallback == imageUrl) {
            return const ColoredBox(color: roomBackdropColor);
          }
          return CachedNetworkImage(
            cacheManager: AppImageCache.manager,
            imageUrl: fallback,
            fit: fit,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            memCacheWidth: decodePx,
            placeholder: (_, _) => const ColoredBox(color: roomBackdropColor),
            errorWidget: (_, _, _) =>
                const ColoredBox(color: roomBackdropColor),
          );
        },
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: roomBackdropColor),
        media,
        if (darkenAlpha > 0)
          ColoredBox(color: Colors.black.withValues(alpha: darkenAlpha)),
      ],
    );
  }
}

int roomBackgroundCachePx(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return (width * dpr).round().clamp(720, 1440);
}

String _roomBackgroundImageUrl(String url, int decodePx) {
  final cdn = MediaUrlUtil.publicAssetUrl(url);
  return SupabaseImageTransform.url(cdn, width: decodePx, quality: 80) ?? cdn;
}

/// Rendered backdrop URLs already warmed this session (bounded).
final LinkedHashSet<String> _warmedBackgrounds = LinkedHashSet<String>();
const int _warmedBackgroundsLimit = 64;

/// Disk only, no decode: asks the render endpoint for a listed room's
/// backdrop at the exact size the room will request, so its first-time
/// server render and the download happen while the user is browsing, not
/// after they tap. Once per URL per session; SVGA/SVG backdrops are skipped.
void warmRoomBackgroundToDisk(BuildContext context, String? url) {
  final raw = url?.trim() ?? '';
  if (raw.isEmpty ||
      MediaUrlUtil.isSvgaUrl(raw) ||
      MediaUrlUtil.isSvgUrl(raw)) {
    return;
  }
  final imageUrl = _roomBackgroundImageUrl(raw, roomBackgroundCachePx(context));
  if (!_warmedBackgrounds.add(imageUrl)) return;
  if (_warmedBackgrounds.length > _warmedBackgroundsLimit) {
    _warmedBackgrounds.remove(_warmedBackgrounds.first);
  }
  unawaited(
    AppImageCache.manager
        .getSingleFile(imageUrl)
        .then<void>((_) {}, onError: (Object _) {}),
  );
}

/// On the tap: decode the backdrop into memory while the route is being
/// pushed. Same provider key [RoomBackgroundMedia] resolves (URL + decode
/// width), so its first frame is a cache hit, or joins this decode in flight.
void precacheRoomBackground(BuildContext context, String? url) {
  final raw = url?.trim() ?? '';
  if (raw.isEmpty ||
      MediaUrlUtil.isSvgaUrl(raw) ||
      MediaUrlUtil.isSvgUrl(raw)) {
    return;
  }
  final decodePx = roomBackgroundCachePx(context);
  final provider = ResizeImage.resizeIfNeeded(
    decodePx,
    null,
    CachedNetworkImageProvider(
      _roomBackgroundImageUrl(raw, decodePx),
      cacheManager: AppImageCache.manager,
    ),
  );
  unawaited(precacheImage(provider, context, onError: (_, _) {}));
}

/// Prefetch host bg, else kick off dashboard-default load + disk warm + precache.
void precacheEffectiveRoomBackground(
  BuildContext context,
  String? roomBackgroundUrl,
) {
  final host = roomBackgroundUrl?.trim() ?? '';
  if (host.isNotEmpty) {
    warmRoomBackgroundToDisk(context, host);
    precacheRoomBackground(context, host);
    return;
  }
  final peeked = DefaultRoomBackgroundStore.peek().trim();
  if (peeked.isNotEmpty) {
    warmRoomBackgroundToDisk(context, peeked);
    precacheRoomBackground(context, peeked);
    return;
  }
  unawaited(() async {
    final dash = await DefaultRoomBackgroundStore.load();
    if (!context.mounted || dash.isEmpty) return;
    warmRoomBackgroundToDisk(context, dash);
    precacheRoomBackground(context, dash);
  }());
}

/// Load dashboard default once (TTL/singleflight) and warm bytes to disk.
/// Safe from list-card builds — once-per-URL via [warmRoomBackgroundToDisk].
void warmDefaultRoomBackground(BuildContext context) {
  final peeked = DefaultRoomBackgroundStore.peek().trim();
  if (peeked.isNotEmpty) {
    warmRoomBackgroundToDisk(context, peeked);
    return;
  }
  unawaited(() async {
    final dash = await DefaultRoomBackgroundStore.load();
    if (!context.mounted || dash.isEmpty) return;
    warmRoomBackgroundToDisk(context, dash);
  }());
}
