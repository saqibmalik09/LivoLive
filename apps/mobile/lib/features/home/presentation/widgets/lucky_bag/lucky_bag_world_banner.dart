import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';
import 'package:sk_live/core/providers/suppress_global_patti_provider.dart';
import 'package:sk_live/core/services/lucky_bag_world_controller.dart';
import 'package:sk_live/core/util/patti_room_navigator.dart';
import 'package:sk_live/core/widgets/svga_player.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_assets.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_preview_bus.dart';

class LuckyBagWorldBanner extends ConsumerStatefulWidget {
  const LuckyBagWorldBanner({
    super.key,
    required this.bag,
    required this.onDismiss,
  });

  final WorldLuckyBagAnnouncement bag;
  final VoidCallback onDismiss;

  @override
  ConsumerState<LuckyBagWorldBanner> createState() =>
      _LuckyBagWorldBannerState();
}

class _LuckyBagWorldBannerState extends ConsumerState<LuckyBagWorldBanner> {
  Timer? _autoDismiss;

  @override
  void initState() {
    super.initState();
    _autoDismiss = Timer(const Duration(seconds: 8), _dismiss);
  }

  @override
  void dispose() {
    _autoDismiss?.cancel();
    super.dispose();
  }

  void _dismiss() {
    if (!mounted) return;
    widget.onDismiss();
  }

  Future<void> _openRoom() async {
    _autoDismiss?.cancel();
    final l10n = context.l10n;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.room_luckyBagTips),
        content: Text(l10n.room_luckyBagEnterRoom),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.common_confirm),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      _dismiss();
      return;
    }
    LuckyBagPreviewBus.markJoinFromBanner(widget.bag.id);
    await PattiRoomNavigator.openLuckyBagRoom(
      context,
      bagId: widget.bag.id,
      roomIdHint: widget.bag.roomId,
      ref: ref,
    );
    if (mounted) _dismiss();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 4;
    return Positioned(
      top: top,
      left: 8,
      right: 8,
      child: GestureDetector(
        onTap: _openRoom,
        child: SizedBox(
          height: 86,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Positioned.fill(
                child: RaveSVGAPlayer(
                  resUrl: LuckyBagAssets.worldBannerSvga,
                  fit: BoxFit.contain,
                  repeat: true,
                ),
              ),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.only(left: 88, right: 74),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${widget.bag.totalCoins}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Image.asset(
                        'assets/rewards/lucky-bag/coin-1.webp',
                        width: 15,
                        height: 15,
                      ),
                      if (widget.bag.recipientCount > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '×${widget.bag.recipientCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 4),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LuckyBagWorldBroadcastHost extends ConsumerWidget {
  const LuckyBagWorldBroadcastHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppress = ref.watch(suppressGlobalPattiProvider);
    if (suppress) return child;

    final state = ref.watch(luckyBagWorldControllerProvider);
    final controller = ref.read(luckyBagWorldControllerProvider.notifier);
    final bag = state.currentBag;

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        child,
        if (bag != null)
          LuckyBagWorldBanner(
            key: ValueKey(bag.id),
            bag: bag,
            onDismiss: controller.dismissCurrent,
          ),
      ],
    );
  }
}
