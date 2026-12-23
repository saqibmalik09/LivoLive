class SupabaseImageTransform {
  SupabaseImageTransform._();

  static const _objectPath = '/storage/v1/object/public/';
  static const _renderPath = '/storage/v1/render/image/public/';

  static const _legacyStorageHosts = <String, String>{
    'sklive.sin.baas.zuvodev.com': 'api.skliveparty.online',
    'pbobnvkscssgfpynmdhl.supabase.co': 'api.skliveparty.online',
    'supabasekong-mnq3vesx0syflb0m0bot3oa2.51.222.81.97.sslip.io':
        'api.skliveparty.online',
  };

  static String rewriteStorageHost(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    try {
      final uri = Uri.parse(trimmed);
      final host = uri.host.toLowerCase();
      final replacement = _legacyStorageHosts[host];
      if (replacement == null) return trimmed;
      return uri.replace(host: replacement, scheme: 'https').toString();
    } catch (_) {
      return trimmed;
    }
  }

  static String? url(
    String? url, {
    int width = 600,
    int? height,
    String resize = 'cover',
    int quality = 85,
  }) {
    if (url == null || url.trim().isEmpty) return url;
    final trimmed = rewriteStorageHost(url.trim());

    if (trimmed.startsWith('data:') ||
        trimmed.toLowerCase().endsWith('.svga') ||
        MediaUrlUtil.isSvgUrl(trimmed) ||
        MediaUrlUtil.isGifUrl(trimmed)) {
      // GIFs must stay raw — image transform freezes them to a still WebP.
      return trimmed;
    }

    final idx = trimmed.indexOf(_objectPath);
    if (idx == -1) return trimmed;

    final base = trimmed.substring(0, idx);
    final rest = trimmed.substring(idx + _objectPath.length);

    final qMark = rest.indexOf('?');
    final pathOnly = qMark == -1 ? rest : rest.substring(0, qMark);

    final params = StringBuffer('?width=$width&quality=$quality&format=webp');
    if (height != null) {
      params.write('&height=$height&resize=$resize');
    }

    return '$base$_renderPath$pathOnly$params';
  }

  /// Storage URL used when the Spaces object is missing (upload not mirrored yet).
  ///
  /// Kept on the API render path so a fallback avatar is still a small WebP,
  /// not the original camera file.
  static String originFallbackUrl(
    String url, {
    int width = 600,
    int? height,
    String resize = 'cover',
    int quality = 85,
  }) {
    final trimmed =
        MediaUrlUtil.storageOriginUrl(url) ?? rewriteStorageHost(url.trim());
    if (trimmed.isEmpty) return trimmed;
    if (MediaUrlUtil.isGifUrl(trimmed) ||
        MediaUrlUtil.isSvgaUrl(trimmed) ||
        MediaUrlUtil.isSvgUrl(trimmed)) {
      return trimmed;
    }
    final idx = trimmed.indexOf(_objectPath);
    if (idx == -1) return trimmed;
    final base = trimmed.substring(0, idx);
    final rest = trimmed.substring(idx + _objectPath.length);
    final qMark = rest.indexOf('?');
    final pathOnly = qMark == -1 ? rest : rest.substring(0, qMark);
    final params = StringBuffer('?width=$width&quality=$quality&format=webp');
    if (height != null) {
      params.write('&height=$height&resize=$resize');
    }
    return '$base$_renderPath$pathOnly$params';
  }
}

class MediaUrlUtil {
  MediaUrlUtil._();

  static const publicCdnBase = 'https://sklive.sfo3.cdn.digitaloceanspaces.com';
  static const _r2DevHost = 'pub-80dc1ca1b3fa42ebbe92e1941dfccda2.r2.dev';
  static const _legacyCdnHost = 'cdn.skliveparty.online';
  static const _spacesOriginHost = 'sklive.sfo3.digitaloceanspaces.com';
  static const _spacesCdnHost = 'sklive.sfo3.cdn.digitaloceanspaces.com';

  static String? nullableMediaUrl(String? url) {
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return publicAssetUrl(trimmed);
  }

  /// Dashboard sometimes stores `/app_assets/...` or an r2.dev host.
  /// Phones load DigitalOcean Spaces CDN for public media.
  static String publicAssetUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
      trimmed = trimmed.substring(1, trimmed.length - 1).trim();
    }
    if (trimmed.startsWith('/')) {
      trimmed = '$publicCdnBase$trimmed';
    } else if (!trimmed.contains('://') &&
        (trimmed.startsWith('app_assets/') ||
            trimmed.startsWith('shop_assets/'))) {
      trimmed = '$publicCdnBase/$trimmed';
    }
    try {
      final uri = Uri.parse(trimmed);
      final host = uri.host.toLowerCase();
      if (host == _r2DevHost || host == _spacesOriginHost) {
        final path = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
        final query = uri.hasQuery ? '?${uri.query}' : '';
        trimmed = '$publicCdnBase$path$query';
      } else if (host == _spacesCdnHost || host == _legacyCdnHost) {
        return trimmed;
      }
    } catch (_) {}
    trimmed = _rewriteSupabasePublicToSpaces(trimmed);
    return SupabaseImageTransform.rewriteStorageHost(trimmed);
  }

  static const _objectPublic = '/storage/v1/object/public/';
  static const _renderPublic = '/storage/v1/render/image/public/';
  static const _storageOrigin = 'https://api.skliveparty.online';
  static const _cdnBucketPrefixes = <String>[
    'profiles/',
    'chat_assets/',
    'posts_assets/',
    'family-logos/',
    'room_backgrounds/',
    'support_attachments/',
    'app_assets/',
    'cp_nest_assets/',
    'game-icons/',
    'shop_assets/',
    'vip_assets/',
    'deep_links/',
    'app-releases/',
  ];

  /// True for public Hostinger/Supabase objects, Spaces origin, and the CDN.
  /// KYC, Google avatars, REST, and signed URLs stay false.
  static bool isPublicMediaUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    try {
      final uri = Uri.parse(trimmed);
      final host = uri.host.toLowerCase();
      if (host == _spacesCdnHost ||
          host == _spacesOriginHost ||
          host == _r2DevHost ||
          host == _legacyCdnHost) {
        return uri.path.isNotEmpty && uri.path != '/';
      }
      final path = uri.path;
      if (path.contains('/real_name_kyc/')) return false;
      return path.contains(_objectPublic) || path.contains(_renderPublic);
    } catch (_) {
      return false;
    }
  }

  /// Fetch URL for a public asset: Spaces CDN when we own the object.
  /// Non-media URLs (API, KYC, Google) are returned unchanged.
  static String cdnFetchUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || !isPublicMediaUrl(trimmed)) return trimmed;
    return publicAssetUrl(trimmed);
  }

  /// Hostinger public object for a CDN/storage URL, used only when Spaces
  /// does not have the file yet. KYC stays on its original URL.
  static String? storageOriginUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    try {
      final uri = Uri.parse(SupabaseImageTransform.rewriteStorageHost(trimmed));
      final path = uri.path;
      if (path.contains('/real_name_kyc/')) return trimmed;
      final objectIdx = path.indexOf(_objectPublic);
      if (objectIdx >= 0) {
        final rest = path.substring(objectIdx + _objectPublic.length);
        if (rest.isEmpty || rest.startsWith('real_name_kyc/')) return trimmed;
        return '$_storageOrigin$_objectPublic$rest';
      }
      final renderIdx = path.indexOf(_renderPublic);
      if (renderIdx >= 0) {
        final rest = path.substring(renderIdx + _renderPublic.length);
        if (rest.isEmpty || rest.startsWith('real_name_kyc/')) return trimmed;
        return '$_storageOrigin$_objectPublic$rest';
      }
      final host = uri.host.toLowerCase();
      if (host != _spacesCdnHost &&
          host != _spacesOriginHost &&
          host != _r2DevHost &&
          host != _legacyCdnHost) {
        return null;
      }
      var key = path.startsWith('/') ? path.substring(1) : path;
      if (key.isEmpty || key.startsWith('real_name_kyc/')) return null;
      final bucketPrefixed = _cdnBucketPrefixes.any(key.startsWith);
      if (!bucketPrefixed) key = 'shop_assets/$key';
      return '$_storageOrigin$_objectPublic$key';
    } catch (_) {
      return null;
    }
  }

  /// Hostinger MinIO public objects → Spaces (same keys as the sync script).
  static String _rewriteSupabasePublicToSpaces(String url) {
    try {
      final uri = Uri.parse(url);
      var idx = uri.path.indexOf(_objectPublic);
      var marker = _objectPublic;
      if (idx < 0) {
        idx = uri.path.indexOf(_renderPublic);
        marker = _renderPublic;
      }
      if (idx < 0) return url;
      var rest = uri.path.substring(idx + marker.length);
      if (rest.startsWith('real_name_kyc/')) return url;
      if (rest.startsWith('shop_assets/')) {
        rest = rest.substring('shop_assets/'.length);
      }
      if (rest.isEmpty) return url;
      return '$publicCdnBase/$rest';
    } catch (_) {
      return url;
    }
  }

  static bool isSvgaUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    try {
      final path = Uri.parse(url.trim()).path.toLowerCase();
      return path.endsWith('.svga');
    } catch (_) {
      return url.trim().toLowerCase().contains('.svga');
    }
  }

  static bool isSvgUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    try {
      final path = Uri.parse(url.trim()).path.toLowerCase();
      return path.endsWith('.svg');
    } catch (_) {
      return url.trim().toLowerCase().contains('.svg');
    }
  }

  /// Profile / room listing GIFs — path or query must stay animated.
  static bool isGifUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final trimmed = url.trim().toLowerCase();
    try {
      final uri = Uri.parse(trimmed);
      final path = uri.path;
      if (path.endsWith('.gif')) return true;
      final fmt = uri.queryParameters['format']?.toLowerCase();
      if (fmt == 'gif') return true;
    } catch (_) {}
    return trimmed.contains('.gif');
  }

  /// Gift animations may be MP4 instead of SVGA; both live in `svga_url`.
  static bool isVideoUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    String path;
    try {
      path = Uri.parse(url.trim()).path.toLowerCase();
    } catch (_) {
      path = url.trim().toLowerCase();
    }
    return path.endsWith('.mp4') ||
        path.endsWith('.m4v') ||
        path.endsWith('.mov') ||
        path.endsWith('.webm');
  }

  static ({String? imageUrl, String? svgaUrl}) resolveEntrancePatti({
    String? imageUrl,
    String? svgaUrl,
  }) {
    final rawImage = nullableMediaUrl(imageUrl);
    final rawSvga = nullableMediaUrl(svgaUrl);
    if (isSvgaUrl(rawSvga)) {
      return (imageUrl: null, svgaUrl: rawSvga);
    }
    if (isSvgaUrl(rawImage)) {
      return (imageUrl: null, svgaUrl: rawImage);
    }
    return (imageUrl: rawImage ?? rawSvga, svgaUrl: null);
  }
}
