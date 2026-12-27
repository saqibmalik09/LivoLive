import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/device_audio_library.dart';
import '../../services/room_shared_audio_queue_controller.dart';
import '../../services/room_shared_audio_sync_controller.dart';

class RoomSharedAudioNowPlayingCard extends StatefulWidget {
  const RoomSharedAudioNowPlayingCard({
    super.key,
    required this.sync,
    required this.queue,
  });

  final RoomSharedAudioSyncController sync;
  final RoomSharedAudioQueueController queue;

  @override
  State<RoomSharedAudioNowPlayingCard> createState() =>
      _RoomSharedAudioNowPlayingCardState();
}

class _RoomSharedAudioNowPlayingCardState
    extends State<RoomSharedAudioNowPlayingCard> {
  double? _dragPosition;
  bool _volumeDragging = false;
  double? _dragVolume;

  RoomSharedAudioSyncController get _sync => widget.sync;

  String _formatTime(double seconds) {
    final total = seconds.floor();
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _sync.session,
      builder: (context, session, _) {
        if (session == null) return const SizedBox.shrink();

        const ink = Color(0xFF0F3D38);
        const inkMuted = Color(0xFF4A7A72);
        const teal = Color(0xFF0F6B5C);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: teal.withValues(alpha: 0.28)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.music_note_rounded, color: teal),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ink,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            session.isPlaying
                                ? 'Playing for room • ${session.startedByName ?? 'User'}'
                                : 'Paused • ${session.startedByName ?? 'User'}',
                            style: const TextStyle(
                              color: inkMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_sync.canControl)
                      IconButton(
                        tooltip: 'Stop',
                        onPressed: () {
                          widget.queue.cancelAutoAdvance();
                          _sync.stopAudio();
                        },
                        icon: const Icon(
                          Icons.stop_rounded,
                          color: Colors.redAccent,
                        ),
                      ),
                  ],
                ),
                if (_sync.canControl)
                  _buildTransportRow(
                    playing: session.isPlaying,
                    teal: teal,
                    ink: ink,
                    inkMuted: inkMuted,
                  ),
                _buildProgressRow(session.duration),
                _buildVolumeRow(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTransportRow({
    required bool playing,
    required Color teal,
    required Color ink,
    required Color inkMuted,
  }) {
    return ValueListenableBuilder<List<DeviceAudioEntry>>(
      valueListenable: widget.queue.queue,
      builder: (context, items, _) {
        final hasQueue = items.isNotEmpty;
        return ValueListenableBuilder<bool>(
          valueListenable: widget.queue.loopOne,
          builder: (context, loopOne, _) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: 'Loop',
                  onPressed: widget.queue.toggleLoopOne,
                  icon: Icon(
                    Icons.repeat_one_rounded,
                    color: loopOne ? teal : inkMuted,
                  ),
                ),
                IconButton(
                  tooltip: 'Previous',
                  onPressed: hasQueue
                      ? () => unawaited(widget.queue.skipToPrevious())
                      : null,
                  icon: Icon(
                    Icons.skip_previous_rounded,
                    color: hasQueue ? ink : inkMuted,
                  ),
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  onPressed: () => unawaited(_sync.togglePlayPause()),
                  icon: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: ink,
                    size: 32,
                  ),
                ),
                IconButton(
                  tooltip: 'Next',
                  onPressed: hasQueue
                      ? () => unawaited(widget.queue.skipToNext())
                      : null,
                  icon: Icon(
                    Icons.skip_next_rounded,
                    color: hasQueue ? ink : inkMuted,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildProgressRow(double sessionDuration) {
    final canSeek = _sync.canControl;
    return ValueListenableBuilder<double>(
      valueListenable: _sync.playbackPosition,
      builder: (context, position, _) {
        return ValueListenableBuilder<double>(
          valueListenable: _sync.playbackDuration,
          builder: (context, duration, _) {
            final max = duration > 1
                ? duration
                : (sessionDuration > 1 ? sessionDuration : 0.0);
            final ready = max > 1;

            final value = ready
                ? (_dragPosition ?? position).clamp(0.0, max)
                : 0.0;

            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                    activeTrackColor: const Color(0xFF0F6B5C),
                    inactiveTrackColor: const Color(
                      0xFF0F3D38,
                    ).withValues(alpha: 0.12),
                    thumbColor: const Color(0xFF0F6B5C),
                    disabledActiveTrackColor: const Color(
                      0xFF0F6B5C,
                    ).withValues(alpha: 0.55),
                    disabledInactiveTrackColor: const Color(
                      0xFF0F3D38,
                    ).withValues(alpha: 0.1),
                    disabledThumbColor: const Color(
                      0xFF0F6B5C,
                    ).withValues(alpha: 0.55),
                  ),
                  child: Slider(
                    value: value,
                    max: ready ? max : 1.0,
                    onChanged: canSeek && ready
                        ? (v) => setState(() => _dragPosition = v)
                        : null,
                    onChangeEnd: canSeek && ready
                        ? (v) {
                            setState(() => _dragPosition = null);
                            unawaited(_sync.seekTo(v));
                          }
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatTime(ready ? value : position),
                        style: TextStyle(
                          color: const Color(0xFF4A7A72).withValues(alpha: 0.9),
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        ready ? _formatTime(max) : '--:--',
                        style: TextStyle(
                          color: const Color(0xFF4A7A72).withValues(alpha: 0.9),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildVolumeRow() {
    final canSet = _sync.canControl;
    return AnimatedBuilder(
      animation: Listenable.merge([
        _sync.playbackVolume,
        _sync.effectiveVolume,
      ]),
      builder: (context, _) {
        final volume =
            (_volumeDragging
                    ? (_dragVolume ?? _sync.playbackVolume.value)
                    : _sync.effectiveVolume.value)
                .clamp(0.0, 1.0);
        return Row(
          children: [
            Icon(
              volume <= 0.01
                  ? Icons.volume_off_rounded
                  : (volume < 0.5
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded),
              color: const Color(0xFF4A7A72),
              size: 20,
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                  activeTrackColor: const Color(0xFF0F6B5C),
                  inactiveTrackColor: const Color(
                    0xFF0F3D38,
                  ).withValues(alpha: 0.12),
                  thumbColor: const Color(0xFF0F6B5C),
                  disabledActiveTrackColor: const Color(
                    0xFF0F6B5C,
                  ).withValues(alpha: 0.55),
                  disabledInactiveTrackColor: const Color(
                    0xFF0F3D38,
                  ).withValues(alpha: 0.1),
                  disabledThumbColor: const Color(
                    0xFF0F6B5C,
                  ).withValues(alpha: 0.55),
                ),
                child: Slider(
                  value: volume,
                  onChangeStart: canSet
                      ? (v) {
                          _sync.beginVolumeDrag();
                          setState(() {
                            _volumeDragging = true;
                            _dragVolume = v;
                          });
                        }
                      : null,
                  onChanged: canSet
                      ? (v) {
                          setState(() => _dragVolume = v);
                          unawaited(_sync.previewVolume(v));
                        }
                      : null,
                  onChangeEnd: canSet
                      ? (v) {
                          _sync.endVolumeDrag();
                          setState(() {
                            _volumeDragging = false;
                            _dragVolume = null;
                          });
                          unawaited(_sync.setVolume(v));
                        }
                      : null,
                ),
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                '${(volume * 100).round()}%',
                textAlign: TextAlign.end,
                style: const TextStyle(color: Color(0xFF4A7A72), fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }
}

class RoomSharedAudioMiniPlayerSheet extends StatelessWidget {
  const RoomSharedAudioMiniPlayerSheet({
    super.key,
    required this.sync,
    required this.queue,
  });

  final RoomSharedAudioSyncController sync;
  final RoomSharedAudioQueueController queue;

  /// Same teal → mint → white as messaging / Room Audio library sheet.
  static const _gradTop = Color(0xFF0FAE9A);
  static const _gradMidTeal = Color(0xFF5FCBBA);
  static const _gradMint = Color(0xFFC9EEE4);
  static const _gradPale = Color(0xFFEEF9F5);
  static const _gradBottom = Color(0xFFFFFFFF);
  static const _inkMuted = Color(0xFF4A7A72);

  static Future<void> show(
    BuildContext context, {
    required RoomSharedAudioSyncController sync,
    required RoomSharedAudioQueueController queue,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      enableDrag: true,
      showDragHandle: false,
      builder: (context) =>
          RoomSharedAudioMiniPlayerSheet(sync: sync, queue: queue),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_gradTop, _gradMidTeal, _gradMint, _gradPale, _gradBottom],
          stops: [0.0, 0.12, 0.32, 0.58, 1.0],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 12, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Now playing',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(
                    Icons.close,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder(
            valueListenable: sync.session,
            builder: (context, session, _) {
              if (session == null) {
                return const Padding(
                  padding: EdgeInsets.fromLTRB(24, 4, 24, 20),
                  child: Text(
                    'No audio is playing in this room right now.',
                    style: TextStyle(color: _inkMuted, fontSize: 12),
                  ),
                );
              }
              return RoomSharedAudioNowPlayingCard(sync: sync, queue: queue);
            },
          ),
        ],
      ),
    );
  }
}
