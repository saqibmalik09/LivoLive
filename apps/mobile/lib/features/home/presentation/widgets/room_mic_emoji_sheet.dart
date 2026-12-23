import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:sk_live/core/providers/room_mic_emoji_provider.dart';
import 'package:sk_live/features/home/presentation/widgets/room_mic_emoji_sender.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class RoomMicEmojiSheet extends ConsumerStatefulWidget {
  const RoomMicEmojiSheet({
    super.key,
    required this.roomId,
    required this.seatIndex,
    this.onSent,
    this.onPersisted,
  });

  final String roomId;
  final int seatIndex;
  final void Function(RoomMicEmoji emoji, String? messageId)? onSent;
  /// Fired after the DB row exists so the room can dedupe chat against postgres.
  final void Function(String localEventId, String serverMessageId)? onPersisted;

  @override
  ConsumerState<RoomMicEmojiSheet> createState() => _RoomMicEmojiSheetState();
}

class _RoomMicEmojiSheetState extends ConsumerState<RoomMicEmojiSheet> {
  String? _sendingEmojiId;
  bool _sendLocked = false;

  Future<void> _send(RoomMicEmoji emoji) async {
    // setState is async, so a second tap in the same frame used to start
    // another send and play a second emoji before the sheet rebuilt.
    if (_sendLocked || _sendingEmojiId != null) return;
    _sendLocked = true;
    setState(() => _sendingEmojiId = emoji.id);

    // Local event id so seat FX + peer fan-out start immediately; RPC
    // persistence runs in parallel and must not block the animation.
    final localEventId = const Uuid().v4();
    widget.onSent?.call(emoji, localEventId);

    if (mounted) Navigator.of(context).pop();

    final result = await sendRoomMicEmoji(
      supabase: Supabase.instance.client,
      roomId: widget.roomId,
      emojiId: emoji.id,
      seatIndex: widget.seatIndex,
    );

    if (!result.success) {
      debugPrint('[MicEmoji] persist failed: ${result.error}');
      return;
    }
    final serverId = result.messageId?.trim() ?? '';
    if (serverId.isNotEmpty) {
      widget.onPersisted?.call(localEventId, serverId);
    }
  }

  static const _ink = Color(0xFF0F3D38);
  static const double _sheetBodyHeight = 280;

  @override
  Widget build(BuildContext context) {
    final emojisAsync = ref.watch(roomMicEmojisForUserProvider);
    final width = MediaQuery.sizeOf(context).width;

    return SizedBox(
      width: width,
      child: Container(
        width: width,
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0FAE9A),
              Color(0xFF5FCBBA),
              Color(0xFFC9EEE4),
              Color(0xFFEEF9F5),
              Color(0xFFFFFFFF),
            ],
            stops: [0.0, 0.12, 0.32, 0.58, 1.0],
          ),
        ),
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(
              'Mic emoji',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.95),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: _sheetBodyHeight,
              width: width,
              child: emojisAsync.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    color: _ink,
                    strokeWidth: 2,
                  ),
                ),
                error: (_, __) => const Center(
                  child: Text(
                    'Could not load emojis',
                    style: TextStyle(color: _ink),
                  ),
                ),
                data: (emojis) {
                  if (emojis.isEmpty) {
                    return const Center(
                      child: Text(
                        'No emojis available',
                        style: TextStyle(color: _ink),
                      ),
                    );
                  }

                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 5,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 1,
                    ),
                    itemCount: emojis.length,
                    itemBuilder: (context, index) {
                      final emoji = emojis[index];
                      final sending = _sendingEmojiId == emoji.id;
                      return GestureDetector(
                        key: ValueKey(emoji.id),
                        onTap: (_sendLocked || sending)
                            ? null
                            : () => _send(emoji),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF0FAE9A).withValues(
                                alpha: 0.22,
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CachedNetworkImage(
                                key: ValueKey(emoji.imageUrl),
                                imageUrl: emoji.imageUrl,
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: double.infinity,
                                errorWidget: (_, __, ___) => const Icon(
                                  Iconsax.emoji_happy,
                                  color: _ink,
                                  size: 28,
                                ),
                              ),
                              if (emoji.isPremium)
                                const Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Icon(
                                    Icons.workspace_premium,
                                    color: Colors.amber,
                                    size: 12,
                                  ),
                                ),
                              if (sending)
                                const Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      color: _ink,
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
