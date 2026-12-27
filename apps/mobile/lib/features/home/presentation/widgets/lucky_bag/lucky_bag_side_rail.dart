import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/lucky_bag_provider.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_assets.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_preview_bus.dart';

/// Small right-rail lucky bag with remaining timer. Anyone in the room,
/// including the sender, can tap it to open.
class LuckyBagSideRail extends ConsumerStatefulWidget {
  const LuckyBagSideRail({super.key, required this.roomId, this.size = 56});

  final String roomId;
  final double size;

  @override
  ConsumerState<LuckyBagSideRail> createState() => _LuckyBagSideRailState();
}

class _LuckyBagSideRailState extends ConsumerState<LuckyBagSideRail> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  LuckyBagActiveBag? _featured(List<LuckyBagActiveBag> bags) {
    final now = DateTime.now().toUtc();
    for (final bag in bags) {
      if (bag.slotsLeft <= 0) continue;
      final expires = bag.expiresAt;
      if (expires != null && !expires.isAfter(now)) continue;
      return bag;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bags =
        ref.watch(roomLuckyBagsProvider(widget.roomId)).valueOrNull ??
        const <LuckyBagActiveBag>[];
    final bag = _featured(bags);
    if (bag == null) return const SizedBox.shrink();

    final left = bag.displayRemaining(DateTime.now().toUtc());
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        onTap: () => LuckyBagPreviewBus.open(bag.id),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              LuckyBagAssets.card,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.contain,
            ),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                LuckyBagAssets.clock(left),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
