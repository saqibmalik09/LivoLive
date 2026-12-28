import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sk_live/core/util/vip_name_color.dart';

void main() {
  test('empty color keeps the default name', () {
    expect(parseVipNameColor(null), isNull);
    expect(parseVipNameColor(''), isNull);
    expect(parseVipNameColor('  '), isNull);
    expect(parseVipNameColor('not-a-color'), isNull);
  });

  test('hex and rgb codes parse', () {
    expect(parseVipNameColor('#F5A'), const Color(0xFFFF55AA));
    expect(parseVipNameColor('FFD700'), const Color(0xFFFFD700));
    expect(parseVipNameColor('#11223344'), const Color(0x44112233));
    expect(parseVipNameColor('rgb(255, 215, 0)'), const Color(0xFFFFD700));
  });

  test('expired VIP does not keep the package color', () {
    final now = DateTime.utc(2026, 12, 28);
    expect(
      vipNameColorActive(vipLevel: 2, vipUntil: null, now: now),
      isTrue,
    );
    expect(
      vipNameColorActive(
        vipLevel: 2,
        vipUntil: now.add(const Duration(days: 1)),
        now: now,
      ),
      isTrue,
    );
    expect(
      vipNameColorActive(
        vipLevel: 2,
        vipUntil: now.subtract(const Duration(minutes: 1)),
        now: now,
      ),
      isFalse,
    );
    expect(vipNameColorActive(vipLevel: 0, now: now), isFalse);
  });
}
