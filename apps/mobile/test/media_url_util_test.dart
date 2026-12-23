import 'package:flutter_test/flutter_test.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/util/room_cover_cache.dart';

void main() {
  const storageAvatar =
      'https://api.skliveparty.online/storage/v1/object/public/profiles/user-1/123.jpg';
  const cdnAvatar =
      'https://sklive.sfo3.cdn.digitaloceanspaces.com/profiles/user-1/123.jpg';

  test('public storage avatars rewrite to the Spaces CDN', () {
    expect(MediaUrlUtil.publicAssetUrl(storageAvatar), cdnAvatar);
    expect(
      MediaUrlUtil.publicAssetUrl(
        'https://sklive.sfo3.digitaloceanspaces.com/profiles/user-1/123.jpg',
      ),
      cdnAvatar,
    );
  });

  test('google avatars and KYC stay on their original host', () {
    const google = 'https://lh3.googleusercontent.com/a/photo=s96-c';
    const kyc =
        'https://api.skliveparty.online/storage/v1/object/public/real_name_kyc/user-1/id.jpg';
    expect(MediaUrlUtil.publicAssetUrl(google), google);
    expect(MediaUrlUtil.publicAssetUrl(kyc), kyc);
  });

  test('CDN display URL is not rewritten into a storage render URL', () {
    expect(
      SupabaseImageTransform.url(cdnAvatar, width: 96, height: 96),
      cdnAvatar,
    );
    expect(
      roomCoverCacheKey(storageAvatar, 320),
      'https://sklive.sfo3.cdn.digitaloceanspaces.com/profiles/user-1/123.jpg',
    );
  });

  test('missing CDN objects fall back to a small storage render', () {
    expect(
      SupabaseImageTransform.originFallbackUrl(
        storageAvatar,
        width: 96,
        height: 96,
      ),
      'https://api.skliveparty.online/storage/v1/render/image/public/profiles/user-1/123.jpg?width=96&quality=85&format=webp&height=96&resize=cover',
    );
    expect(
      MediaUrlUtil.storageOriginUrl(cdnAvatar),
      storageAvatar,
    );
  });

  test('storage render URLs rewrite to the Spaces CDN object', () {
    expect(
      MediaUrlUtil.publicAssetUrl(
        'https://api.skliveparty.online/storage/v1/render/image/public/profiles/user-1/123.jpg?width=96',
      ),
      cdnAvatar,
    );
  });
}
