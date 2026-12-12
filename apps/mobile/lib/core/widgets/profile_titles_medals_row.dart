import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/profile_provider.dart';
import 'package:sk_live/core/widgets/user_badge_chip.dart';

class ProfileTitlesMedalsRow extends ConsumerWidget {
  const ProfileTitlesMedalsRow({
    super.key,
    required this.userId,
    this.compact = false,
    this.includeLevelBadges = true,
    this.includeTitles = true,
    this.includeMedals = true,
    this.fullBleed = false,
    this.alignStart = false,
    this.dense = false,
  });

  final String userId;
  final bool compact;
  final bool includeLevelBadges;
  final bool includeTitles;
  final bool includeMedals;
  final bool fullBleed;
  /// When true, badge rows hug the left (chat). Default stays centered (profile).
  final bool alignStart;
  /// Extra-small chips for room chat comments.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badgesAsync = ref.watch(userBadgesProvider(userId));

    final levelH = dense ? 11.0 : (compact ? 16.0 : 20.0);
    final titleH = dense ? 12.0 : (compact ? 18.0 : 22.0);
    final medalH = dense ? 16.0 : (compact ? 26.0 : 32.0);
    final vipH = dense ? 9.0 : (compact ? 12.0 : 14.0);
    final gap = dense ? 4.0 : (compact ? 8.0 : 10.0);

    return badgesAsync.when(
      data: (badges) {
        if (badges.isEmpty) return const SizedBox.shrink();

        final levelBadges = includeLevelBadges
            ? badges
                  .where((b) => b.type != 'medal' && b.type != 'title')
                  .toList()
            : <UserBadgeModel>[];
        final titleBadges = includeTitles
            ? badges.where((b) => b.type == 'title').toList()
            : <UserBadgeModel>[];
        final medalBadges = includeMedals
            ? badges.where((b) => b.type == 'medal').toList()
            : <UserBadgeModel>[];

        if (levelBadges.isEmpty && titleBadges.isEmpty && medalBadges.isEmpty) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment:
              alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (levelBadges.isNotEmpty)
              _HScrollRow(
                height: levelH + 4,
                alignStart: alignStart,
                children: levelBadges
                    .map(
                      (b) => UserBadgeChip(
                        badge: b,
                        height: b.type == 'vip' ? vipH : levelH,
                      ),
                    )
                    .toList(),
              ),
            if (titleBadges.isNotEmpty) ...[
              if (levelBadges.isNotEmpty) SizedBox(height: gap),
              _HScrollRow(
                height: titleH + (dense ? 2 : 4),
                alignStart: alignStart,
                children: titleBadges
                    .map((b) => UserBadgeChip(badge: b, height: titleH))
                    .toList(),
              ),
            ],
            if (medalBadges.isNotEmpty) ...[
              if (levelBadges.isNotEmpty || titleBadges.isNotEmpty)
                SizedBox(height: gap),
              _HScrollRow(
                height: medalH + (dense ? 2 : 4),
                alignStart: alignStart,
                children: medalBadges
                    .map((b) => UserBadgeChip(badge: b, height: medalH))
                    .toList(),
              ),
            ],
          ],
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

class _HScrollRow extends StatelessWidget {
  const _HScrollRow({
    required this.height,
    required this.children,
    this.alignStart = false,
  });

  final double height;
  final List<Widget> children;
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    final row = Row(
      mainAxisSize: alignStart ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment:
          alignStart ? MainAxisAlignment.start : MainAxisAlignment.center,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          children[i],
        ],
      ],
    );

    return SizedBox(
      height: height,
      width: alignStart ? null : double.infinity,
      child: alignStart
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: row,
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: row,
                  ),
                );
              },
            ),
    );
  }
}
