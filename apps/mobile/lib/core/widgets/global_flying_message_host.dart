import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/suppress_global_patti_provider.dart';
import 'package:sk_live/core/providers/world_patti_visible_provider.dart';
import 'package:sk_live/core/services/global_flying_message_controller.dart';
import 'package:sk_live/core/util/app_constants.dart';
import 'package:sk_live/features/home/presentation/widgets/global_flying_message_overlay.dart';

class GlobalFlyingMessageHost extends ConsumerWidget {
  const GlobalFlyingMessageHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppConstants.useRealtimeGateway) {
      return child;
    }

    final suppress = ref.watch(suppressGlobalPattiProvider);
    final worldVisible = ref.watch(worldPattiVisibleProvider);
    // Keep the controller alive so gateway + realtime stay subscribed.
    ref.watch(globalFlyingMessageControllerProvider);
    if (suppress || !worldVisible) return child;

    final broadcastState = ref.watch(globalFlyingMessageControllerProvider);
    final current = broadcastState.current;
    final controller = ref.read(globalFlyingMessageControllerProvider.notifier);

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        child,
        if (current != null)
          GlobalFlyingMessageOverlay(
            key: ValueKey('${current.id}_${broadcastState.playSeq}'),
            content: current.content,
            avatarUrl: current.avatarUrl,
            roomId: current.roomId,
            imageUrl: current.imageUrl,
            svgaUrl: current.svgaUrl,
            onFinished: controller.onFinished,
            onOff: controller.turnOff,
          ),
      ],
    );
  }
}
