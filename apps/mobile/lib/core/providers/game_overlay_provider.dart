import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final gameOverlayOpenProvider = StateProvider<int>((ref) => 0);

/// Counts its subtree as an open game for as long as it is mounted.
///
/// The room pauses speaker-level animation, gift flights, full-screen gifts,
/// entrance and lucky effects and the reconcile poll while this count is
/// above zero. Any sheet or page that hosts a game must sit inside one of
/// these, or the room keeps running all of that behind the game.
class GameOverlayScope extends StatefulWidget {
  const GameOverlayScope({super.key, required this.child});

  final Widget child;

  @override
  State<GameOverlayScope> createState() => _GameOverlayScopeState();
}

class _GameOverlayScopeState extends State<GameOverlayScope> {
  ProviderContainer? _container;

  @override
  void initState() {
    super.initState();
    final container = ProviderScope.containerOf(context, listen: false);
    _container = container;
    scheduleMicrotask(() => _bump(container, 1));
  }

  @override
  void dispose() {
    final container = _container;
    if (container != null) scheduleMicrotask(() => _bump(container, -1));
    super.dispose();
  }

  static void _bump(ProviderContainer container, int delta) {
    final notifier = container.read(gameOverlayOpenProvider.notifier);
    final next = notifier.state + delta;
    notifier.state = next < 0 ? 0 : next;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
