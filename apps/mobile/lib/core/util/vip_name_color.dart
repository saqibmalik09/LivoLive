import 'package:flutter/material.dart';

/// Parses an admin-entered VIP name color. Empty or invalid values return null
/// so the name keeps its current color.
Color? parseVipNameColor(String? raw) {
  if (raw == null) return null;
  final value = raw.trim();
  if (value.isEmpty) return null;

  final rgb = RegExp(
    r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([01]?(?:\.\d+)?))?\s*\)$',
    caseSensitive: false,
  ).firstMatch(value);
  if (rgb != null) {
    final r = int.parse(rgb.group(1)!);
    final g = int.parse(rgb.group(2)!);
    final b = int.parse(rgb.group(3)!);
    if (r > 255 || g > 255 || b > 255) return null;
    var a = 255;
    final alphaRaw = rgb.group(4);
    if (alphaRaw != null) {
      final alpha = double.tryParse(alphaRaw);
      if (alpha == null || alpha < 0 || alpha > 1) return null;
      a = (alpha * 255).round().clamp(0, 255);
    }
    return Color.fromARGB(a, r, g, b);
  }

  var hex = value.startsWith('#') ? value.substring(1) : value;
  if (hex.length == 3 || hex.length == 4) {
    hex = hex.split('').map((c) => '$c$c').join();
  }
  if (hex.length != 6 && hex.length != 8) return null;
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) return null;

  final parsed = int.parse(hex, radix: 16);
  if (hex.length == 6) {
    return Color(0xFF000000 | parsed);
  }
  // CSS #RRGGBBAA -> Flutter AARRGGBB
  final rgbPart = parsed >> 8;
  final alpha = parsed & 0xFF;
  return Color((alpha << 24) | rgbPart);
}

bool vipNameColorActive({
  required int vipLevel,
  DateTime? vipUntil,
  DateTime? now,
}) {
  if (vipLevel <= 0) return false;
  if (vipUntil == null) return true;
  return vipUntil.isAfter(now ?? DateTime.now());
}

DateTime? parseVipUntil(dynamic raw) {
  if (raw == null) return null;
  return DateTime.tryParse(raw.toString());
}
