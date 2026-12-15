import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:sk_live/core/providers/room_mic_emoji_provider.dart';
import 'package:sk_live/features/home/presentation/widgets/room_mic_emoji_sender.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RoomMicEmojiSheet extends ConsumerStatefulWidget {
  const RoomMicEmojiSheet({
    super.key,
    required this.roomId,
    required this.seatIndex,
    this.onSent,
  });

  final String roomId;
  final int seatIndex;
  final void Function(RoomMicEmoji emoji, String? messageId)? onSent;

  @override
  ConsumerState<RoomMicEmojiSheet> createState() => _RoomMicEmojiSheetState();
}

class _RoomMicEmojiSheetState extends ConsumerState<RoomMicEmojiSheet> {
  String? _sendingEmojiId;

  Future<void> _send(RoomMicEmoji emoji) async {
    if (_sendingEmojiId != null) return;
    setState(() => _sendingEmojiId = emoji.id);

    final result = await sendRoomMicEmoji(
      supabase: Supabase.instance.client,
      roomId: widget.roomId,
      emojiId: emoji.id,
      seatIndex: widget.seatIndex,
    );

    if (!mounted) return;

    if (result.success) {
      widget.onSent?.call(emoji, result.messageId);
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? 'Could not send emoji')),
      );
      setState(() => _sendingEmojiId = null);
    }
  }

  static const _ink = Color(0xFF0F3D38);

  @override
  Widget build(BuildContext context) {
    final emojisAsync = ref.watch(roomMicEmojisForUserProvider);

    return Container(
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
          const SizedBox(height: 14),
          Text(
            'Mic emoji',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.95),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          emojisAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(
                color: _ink,
                strokeWidth: 2,
              ),
            ),
            error: (_, __) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load emojis',
                style: TextStyle(color: _ink),
              ),
            ),
            data: (emojis) {
              if (emojis.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No emojis available',
                    style: TextStyle(color: _ink),
                  ),
                );
              }

              return SizedBox(
                height: 240,
                child: GridView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                    childAspectRatio: 1,
                  ),
                  itemCount: emojis.length,
                  itemBuilder: (context, index) {
                    final emoji = emojis[index];
                    final sending = _sendingEmojiId == emoji.id;
                    return GestureDetector(
                      onTap: sending ? null : () => _send(emoji),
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
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
