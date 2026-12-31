import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/lucky_bag_provider.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_assets.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_preview_bus.dart';

/// Mini red packet in room comments. Anyone in the broadcast can tap it.
class LuckyBagChatCard extends ConsumerWidget {
  const LuckyBagChatCard({
    super.key,
    required this.roomId,
    required this.bagId,
    this.senderName,
  });

  final String roomId;
  final String bagId;
  final String? senderName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bags = ref.watch(roomLuckyBagsProvider(roomId)).valueOrNull;
    LuckyBagActiveBag? bag;
    if (bags != null) {
      for (final item in bags) {
        if (item.id == bagId) {
          bag = item;
          break;
        }
      }
    }
    final now = DateTime.now().toUtc();
    final claimedByMe = luckyBagClaimedByMe(ref, roomId, bagId);
    final live = bagId.isNotEmpty &&
        !claimedByMe &&
        (bag == null ||
            (bag.slotsLeft > 0 && bag.displayRemaining(now) > Duration.zero));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: live ? () => LuckyBagPreviewBus.open(bagId) : null,
          child: Opacity(
            opacity: live ? 1 : 0.45,
            child: SizedBox(
              width: 92,
              height: 108,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Image.asset(
                    LuckyBagAssets.card,
                    width: 92,
                    height: 108,
                    fit: BoxFit.contain,
                  ),
                  const Align(
                    alignment: Alignment(0, 0.08),
                    child: Text(
                      'Go',
                      style: TextStyle(
                        color: Color(0xFFE24A12),
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
