import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/room_youtube_session.dart';
import '../../services/room_youtube_sync_controller.dart';

class RoomYoutubePlayerHost extends StatefulWidget {
  const RoomYoutubePlayerHost({
    super.key,
    required this.controller,
    this.coveredByRoomFx,
  });

  final RoomYoutubeSyncController controller;

  /// When true, the iframe OverlayPortal is parked at 1×1 so HTML5 video
  /// cannot paint over lucky-win / gift SVGAs. Layout size stays 16:9.
  final ValueListenable<bool>? coveredByRoomFx;

  static const double radius = 16;

  @override
  State<RoomYoutubePlayerHost> createState() => _RoomYoutubePlayerHostState();
}

class _RoomYoutubePlayerHostState extends State<RoomYoutubePlayerHost> {
  final GlobalKey _playerTreeKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RoomYoutubeSession?>(
      valueListenable: widget.controller.session,
      builder: (context, session, _) {
        if (session == null || !session.isActive) {
          return const SizedBox.shrink();
        }

        final coverListenable = widget.coveredByRoomFx;
        if (coverListenable == null) {
          return KeyedSubtree(
            key: _playerTreeKey,
            child: _framedPlayer(session),
          );
        }

        return ValueListenableBuilder<bool>(
          valueListenable: coverListenable,
          builder: (context, covered, _) {
            final live = KeyedSubtree(
              key: _playerTreeKey,
              child: _framedPlayer(session),
            );
            if (!covered) return live;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                _layoutShell(child: _coverPlate(session.videoId)),
                Offstage(
                  offstage: true,
                  child: SizedBox(width: 1, height: 1, child: live),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _layoutShell({required Widget child}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: AspectRatio(aspectRatio: 16 / 9, child: child),
    );
  }

  Widget _coverPlate(String videoId) {
    return Material(
      color: Colors.black,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
          child: Image.network(
            'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    );
  }

  Widget _framedPlayer(RoomYoutubeSession session) {
    return _layoutShell(
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
        elevation: 4,
        shadowColor: Colors.black54,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(RoomYoutubePlayerHost.radius),
            clipBehavior: Clip.antiAlias,
            child: _YoutubePlayerSurface(
              controller: widget.controller,
              session: session,
            ),
          ),
        ),
      ),
    );
  }
}

class _YoutubePlayerSurface extends StatelessWidget {
  const _YoutubePlayerSurface({
    required this.controller,
    required this.session,
  });

  final RoomYoutubeSyncController controller;
  final RoomYoutubeSession session;

  @override
  Widget build(BuildContext context) {
    return controller.backend.buildPlayer(
      videoId: session.videoId,
      startAtSeconds: session.startAtSeconds,
      autoPlay: session.isPlaying,
      showControls: session.canControl,
    );
  }
}
