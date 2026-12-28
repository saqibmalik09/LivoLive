import 'package:flutter_test/flutter_test.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/core/widgets/vip_mic_wave.dart';

void main() {
  const assets = VipUiAssets(
    byLevel: {
      2: VipLevelUiArt(micWaveUrl: 'https://cdn.example/vip2.svga'),
    },
  );

  test('no VIP keeps the default speaking waves', () {
    expect(
      vipMicWaveUrlForSeatUser(
        user: {'id': 'u1', 'vip_level': 0},
        assets: assets,
      ),
      '',
    );
  });

  test('active VIP uses that level wave', () {
    expect(
      vipMicWaveUrlForSeatUser(
        user: {'id': 'u2', 'vip_level': 2},
        assets: assets,
      ),
      'https://cdn.example/vip2.svga',
    );
  });

  test('expired VIP keeps the default speaking waves', () {
    expect(
      vipMicWaveUrlForSeatUser(
        user: {
          'id': 'u3',
          'vip_level': 2,
          'vip_until': '2020-01-01T00:00:00Z',
        },
        assets: assets,
      ),
      '',
    );
  });

  test('empty package wave keeps the default speaking waves', () {
    expect(
      vipMicWaveUrlForSeatUser(
        user: {'id': 'u4', 'vip_level': 1},
        assets: assets,
      ),
      '',
    );
  });
}
