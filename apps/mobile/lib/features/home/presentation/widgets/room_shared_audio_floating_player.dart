import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/device_audio_library.dart';
import '../../services/room_shared_audio_queue_controller.dart';
import '../../services/room_shared_audio_session.dart';
import '../../services/room_shared_audio_sync_controller.dart';

class RoomSharedAudioFloatingPlayer extends StatefulWidget {
  const RoomSharedAudioFloatingPlayer({
    super.key,
    required this.sync,
    required this.queue,
    this.onOpenLibrary,
    this.bottomInset = 72,
    this.topInset = 56,
  });

  final RoomSharedAudioSyncController sync;
  final RoomSharedAudioQueueController queue;
  final VoidCallback? onOpenLibrary;
  final double bottomInset;
  final double topInset;

  @override
  RoomSharedAudioFloatingPlayerState createState() =>
      RoomSharedAudioFloatingPlayerState();
}

class RoomSharedAudioFloatingPlayerState
    extends State<RoomSharedAudioFloatingPlayer> {
  static const double _panelWidth = 300;
  static const double _panelHeight = 118;

  bool _volumeDragging = false;
  double? _dragVolume;
  Offset? _position;

  RoomSharedAudioSyncController get _sync => widget.sync;
  RoomSharedAudioQueueController get _queue => widget.queue;

  @override
  void initState() {
    super.initState();
    widget.sync.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.sync.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    final active = widget.sync.session.value?.isActive == true;
    if (!active && _position != null) {
      _position = null;
      _volumeDragging = false;
      _dragVolume = null;
      if (mounted) setState(() {});
    }
  }

  Offset _defaultPosition(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    return Offset(
      size.width - pad.right - _panelWidth - 12,
      size.height - pad.bottom - widget.bottomInset - _panelHeight - 8,
    );
  }

  Offset _clampPosition(Offset pos, BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final minX = pad.left + 6;
    final maxX = math.max(minX, screen.width - pad.right - _panelWidth - 6);
    final minY = pad.top + widget.topInset;
    final maxY = math.max(
      minY,
      screen.height - pad.bottom - widget.bottomInset - _panelHeight,
    );
    return Offset(pos.dx.clamp(minX, maxX), pos.dy.clamp(minY, maxY));
  }

  void _onPanUpdate(DragUpdateDetails d, BuildContext context) {
    setState(() {
      final base = _position ?? _defaultPosition(context);
      _position = _clampPosition(base + d.delta, context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _sync.session,
      builder: (context, session, _) {
        // Viewers hear the mixed mic. The spinning disc is not shown.
        if (session == null || !session.isActive || !_sync.canControl) {
          return const SizedBox.shrink();
        }

        final pos = _clampPosition(
          _position ?? _defaultPosition(context),
          context,
        );

        return Positioned(
          left: pos.dx,
          top: pos.dy,
          child: _buildPanel(session),
        );
      },
    );
  }

  Widget _wrapDraggable({required Widget child}) {
    return GestureDetector(
      onPanUpdate: (d) => _onPanUpdate(d, context),
      child: child,
    );
  }

  Widget _buildPanel(RoomSharedAudioSession session) {
    final canControl = _sync.canControl;

    return _wrapDraggable(
      child: Material(
        color: Colors.transparent,
        elevation: 10,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: _panelWidth,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              AnimatedBuilder(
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
                            : Icons.volume_up_rounded,
                        color: Colors.white70,
                        size: 18,
                      ),
                      Expanded(child: _buildVolumeSlider(canControl)),
                      SizedBox(
                        width: 36,
                        child: Text(
                          '${(volume * 100).round()}%',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              ValueListenableBuilder<List<DeviceAudioEntry>>(
                valueListenable: _queue.queue,
                builder: (context, items, _) {
                  final hasQueue = items.isNotEmpty;
                  return ValueListenableBuilder<bool>(
                    valueListenable: _queue.loopOne,
                    builder: (context, loopOne, _) {
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _transportBtn(
                            icon: Icons.repeat_one_rounded,
                            enabled: canControl,
                            active: loopOne,
                            onTap: canControl ? _queue.toggleLoopOne : null,
                          ),
                          _transportBtn(
                            icon: Icons.skip_previous_rounded,
                            enabled: canControl && hasQueue,
                            onTap: canControl && hasQueue
                                ? () => unawaited(_queue.skipToPrevious())
                                : null,
                          ),
                          _playBtn(
                            playing: session.isPlaying,
                            enabled: canControl,
                            onTap: canControl
                                ? () => unawaited(_sync.togglePlayPause())
                                : null,
                          ),
                          _transportBtn(
                            icon: Icons.skip_next_rounded,
                            enabled: canControl && hasQueue,
                            onTap: canControl && hasQueue
                                ? () => unawaited(_queue.skipToNext())
                                : null,
                          ),
                          if (widget.onOpenLibrary != null)
                            _transportBtn(
                              icon: Icons.queue_music_rounded,
                              enabled: true,
                              onTap: widget.onOpenLibrary,
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _transportBtn({
    required IconData icon,
    required bool enabled,
    VoidCallback? onTap,
    bool active = false,
  }) {
    final color = !enabled
        ? Colors.white38
        : (active ? const Color(0xFF4FC3F7) : Colors.white);
    return SizedBox(
      width: 40,
      height: 40,
      child: IconButton(
        padding: EdgeInsets.zero,
        onPressed: enabled ? onTap : null,
        icon: Icon(icon, color: color, size: 24),
      ),
    );
  }

  Widget _playBtn({
    required bool playing,
    required bool enabled,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: enabled ? onTap : null,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: enabled
                ? const Color(0xFF7E57C2)
                : Colors.grey.withValues(alpha: 0.5),
            size: 28,
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeSlider(bool canSet) {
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
        return SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: const Color(0xFF4CAF50),
            inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
            thumbColor: Colors.white,
            disabledActiveTrackColor: const Color(
              0xFF4CAF50,
            ).withValues(alpha: 0.5),
            disabledThumbColor: Colors.white70,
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
        );
      },
    );
  }
}
