import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/vip_name_color_provider.dart';

/// Full name painted in the holder's VIP package color. Other users keep
/// [style] unchanged. Empty package color also keeps [style].
class VipColoredName extends ConsumerWidget {
  const VipColoredName({
    super.key,
    required this.name,
    this.userId,
    this.vipLevel,
    this.vipUntil,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String name;
  final String? userId;
  final int? vipLevel;
  final DateTime? vipUntil;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = style ?? DefaultTextStyle.of(context).style;
    final colors = ref.watch(vipNameColorsByLevelProvider);
    final color = _resolveColor(ref, colors);
    return Text(
      name,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      style: color == null ? fallback : fallback.copyWith(color: color),
    );
  }

  Color? _resolveColor(WidgetRef ref, Map<int, Color> colors) {
    if (colors.isEmpty) return null;

    final hintedLevel = vipLevel;
    if (hintedLevel != null && hintedLevel <= 0) return null;

    final hinted = hintedLevel == null
        ? null
        : vipNameColorForIdentity(
            colorsByLevel: colors,
            identity: UserVipIdentity(
              vipLevel: hintedLevel,
              vipUntil: vipUntil,
            ),
          );

    final id = userId?.trim() ?? '';
    if (id.isEmpty) return hinted;

    final cached = UserVipLevelCache.now(id);
    if (cached != null) {
      return vipNameColorForIdentity(colorsByLevel: colors, identity: cached);
    }

    final async = ref.watch(userVipIdentityProvider(id));
    return async.maybeWhen(
      data: (identity) =>
          vipNameColorForIdentity(colorsByLevel: colors, identity: identity),
      orElse: () => hinted,
    );
  }
}
