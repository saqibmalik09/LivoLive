import 'package:flutter/material.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';

class VipBadgeTabBar extends StatelessWidget {
  const VipBadgeTabBar({
    super.key,
    required this.planCount,
    required this.selectedIndex,
    required this.onSelected,
    this.levels,
  });

  final int planCount;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<int>? levels;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: planCount,
        separatorBuilder: (_, __) => const SizedBox(width: 18),
        itemBuilder: (context, index) {
          final isSelected = selectedIndex == index;
          final level = (levels != null && index < levels!.length)
              ? levels![index]
              : index + 1;
          return GestureDetector(
            onTap: () => onSelected(index),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  context.l10n.profile_vipLevel(level),
                  style: TextStyle(
                    color: isSelected
                        ? const Color(0xFFFFD76A)
                        : Colors.white.withValues(alpha: 0.55),
                    fontSize: isSelected ? 16 : 14,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 2,
                  width: isSelected ? 28 : 0,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFD76A),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
