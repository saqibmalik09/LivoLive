import 'package:flutter/material.dart';

import '../../services/room_shared_audio_sync_controller.dart';

/// Compact title chip while a song is mixed into the room, same role as
/// the TikTok live music chip. Tap opens the Music sheet for managers.
class RoomMusicChip extends StatelessWidget {
  const RoomMusicChip({
    super.key,
    required this.sync,
    this.onTap,
  });

  final RoomSharedAudioSyncController sync;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: sync.session,
      builder: (context, session, _) {
        if (session == null || !session.isActive) {
          return const SizedBox.shrink();
        }
        final title = session.title.trim().isEmpty ? 'Music' : session.title;
        return Padding(
          padding: const EdgeInsets.only(left: 6),
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 108),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white,
                    size: 12,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
