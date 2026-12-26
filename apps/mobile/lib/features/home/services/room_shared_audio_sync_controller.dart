import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sk_live/core/services/orbit_voice_session_service.dart';
import 'package:sk_live/core/util/app_constants.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'room_bgm_mixer.dart';
import 'room_realtime_socket.dart';
import 'room_shared_audio_session.dart';

/// Room music now follows TikTok: the DJ mixes the song into the published
/// mic. Viewers hear that one LiveKit track and never open a second player.
class RoomSharedAudioSyncController {
  RoomSharedAudioSyncController({
    required this.roomId,
    required String? Function() currentUserId,
    required String Function() currentUsername,
    required bool Function() canManageRoom,
    required void Function(Map<String, dynamic> state) onLocalStateUpdate,
    Future<void> Function(Map<String, dynamic> state)? broadcastState,
  }) : _currentUserId = currentUserId,
       _currentUsername = currentUsername,
       _canManageRoom = canManageRoom,
       _onLocalStateUpdate = onLocalStateUpdate,
       _broadcastState = broadcastState {
    _liveControllers.add(this);
    _bindMixerEvents();
  }

  static const String mixedAudioUrl = 'rtc://room-bgm';

  static const Duration _dbDebounceDuration = Duration(seconds: 8);
  static const Duration _viewerPollIntervalIdle = Duration(seconds: 5);
  static const Duration _viewerPollIntervalActive = Duration(seconds: 20);
  static const double _lateJoinExtrapolateCapSeconds = 45;
  static const Duration _liveVolumeBroadcastMinInterval = Duration(
    milliseconds: 120,
  );
  static const double _liveVolumeBroadcastMinDelta = 0.03;
  static const double _nearEndToleranceSeconds = 0.45;

  final String roomId;
  String? Function() _currentUserId;
  String Function() _currentUsername;
  bool Function() _canManageRoom;
  void Function(Map<String, dynamic> state) _onLocalStateUpdate;
  Future<void> Function(Map<String, dynamic> state)? _broadcastState;

  String? Function() get currentUserId => _currentUserId;
  String Function() get currentUsername => _currentUsername;
  bool Function() get canManageRoom => _canManageRoom;
  void Function(Map<String, dynamic> state) get onLocalStateUpdate =>
      _onLocalStateUpdate;
  Future<void> Function(Map<String, dynamic> state)? get broadcastState =>
      _broadcastState;

  void reattach({
    required String? Function() currentUserId,
    required String Function() currentUsername,
    required bool Function() canManageRoom,
    required void Function(Map<String, dynamic> state) onLocalStateUpdate,
    Future<void> Function(Map<String, dynamic> state)? broadcastState,
  }) {
    _currentUserId = currentUserId;
    _currentUsername = currentUsername;
    _canManageRoom = canManageRoom;
    _onLocalStateUpdate = onLocalStateUpdate;
    _broadcastState = broadcastState;
  }

  final ValueNotifier<RoomSharedAudioSession?> session = ValueNotifier(null);
  final ValueNotifier<double> playbackPosition = ValueNotifier(0);
  final ValueNotifier<double> playbackDuration = ValueNotifier(0);
  final ValueNotifier<double> playbackVolume = ValueNotifier(1.0);
  final ValueNotifier<double> effectiveVolume = ValueNotifier(1.0);

  static final Set<RoomSharedAudioSyncController> _liveControllers =
      <RoomSharedAudioSyncController>{};

  bool _halted = false;
  bool _mixing = false;
  String? _lastMixError;
  String? _localPlayPath;
  bool _nearEndArmed = true;
  bool _naturalCompleteFired = false;
  Timer? _positionTimer;
  StreamSubscription<String>? _mixerEvents;

  static Future<void> haltAllPlayback() async {
    await haltPlaybackExceptRoom(null);
  }

  static Future<void> haltPlaybackExceptRoom(String? keepRoomId) async {
    final controllers = _liveControllers.toList(growable: false);
    for (final controller in controllers) {
      if (keepRoomId != null && controller.roomId == keepRoomId) continue;
      await _haltController(controller);
    }
  }

  static Future<void> haltPlaybackForRoom(String roomId) async {
    final controllers = _liveControllers.toList(growable: false);
    for (final controller in controllers) {
      if (controller.roomId != roomId) continue;
      await _haltController(controller);
    }
  }

  static Future<void> _haltController(
    RoomSharedAudioSyncController controller,
  ) async {
    controller._halted = true;
    controller.stopRemotePoll();
    controller._stopHeartbeatTimer();
    controller._stopPositionTimer();
    await controller._stopMixer();
  }

  Future<void> reassertPlaybackOutput() async {
    if (_halted || !_mixing) return;
    await RoomBgmMixer.instance.attach();
  }

  void _bindMixerEvents() {
    unawaited(RoomBgmMixer.instance.ensureListening());
    _mixerEvents = RoomBgmMixer.instance.events.listen((event) {
      if (_halted || !_mixing) return;
      if (event == 'ended') {
        _fireNaturalComplete('mixer_ended');
      } else if (event == 'failed') {
        debugPrint('[RoomSharedAudio] mixer failed');
        unawaited(stopAudio(reason: 'mixer_failed', force: true));
      }
    });
  }

  void _resetNaturalCompleteGuards() {
    _nearEndArmed = true;
    _naturalCompleteFired = false;
  }

  void _fireNaturalComplete(String reason) {
    if (_suppressNaturalComplete || _halted) return;
    if (_naturalCompleteFired) return;
    if (isQueueAdvancing?.call() == true) return;
    if (!isUploader) return;
    _naturalCompleteFired = true;
    debugPrint('[RoomSharedAudio] natural complete ($reason)');
    final handler = onNaturalComplete;
    if (handler != null) {
      handler();
    } else {
      unawaited(stopAudio(reason: 'natural_complete'));
    }
  }

  void _maybeFireNearEndComplete(double position) {
    if (_suppressNaturalComplete || _halted || _naturalCompleteFired) return;
    if (!isUploader) return;
    final current = session.value;
    if (current == null || !current.isActive || !current.isPlaying) return;
    final dur = playbackDuration.value > 0
        ? playbackDuration.value
        : current.duration;
    if (dur < 2) return;
    if (position < dur - _nearEndToleranceSeconds) {
      _nearEndArmed = true;
      return;
    }
    if (!_nearEndArmed) return;
    _nearEndArmed = false;
    _fireNaturalComplete('near_end');
  }

  Timer? _heartbeatTimer;
  Timer? _viewerPollTimer;
  Timer? _dbDebounceTimer;
  Timer? _liveVolumeBroadcastTimer;
  String? _lastLocalUpdatedAt;
  String? _lastAppliedUpdatedAt;
  String? _lastAppliedControlUpdatedAt;
  double _lastSyncedRemoteTimestamp = 0;
  bool _applying = false;
  bool _volumeDragActive = false;
  double? _pendingLiveVolume;
  double? _lastBroadcastVolume;
  DateTime? _lastLiveVolumeBroadcastAt;
  Map<String, dynamic>? _pendingState;
  Map<String, dynamic>? _pendingDbState;

  VoidCallback? onNaturalComplete;
  bool Function()? isQueueAdvancing;
  bool _suppressNaturalComplete = false;

  bool get isPlayerVisible => session.value?.isActive == true;

  bool get isUploader {
    final me = currentUserId();
    final starter = session.value?.startedBy;
    return me != null &&
        starter != null &&
        me.isNotEmpty &&
        starter.isNotEmpty &&
        me == starter;
  }

  bool get isRoomManager => canManageRoom();

  bool get canControl => isUploader || isRoomManager;

  bool get canAdd {
    if (currentUserId() == null) return false;
    final current = session.value;
    return current == null || !current.isActive;
  }

  bool get isController => isUploader;

  Future<T> runWithoutNaturalComplete<T>(Future<T> Function() fn) async {
    _suppressNaturalComplete = true;
    try {
      return await fn();
    } finally {
      _suppressNaturalComplete = false;
    }
  }

  Future<void> syncFromRoomState(Map<String, dynamic>? state) async {
    await _applyState(_withLateJoinExtrapolation(state));
  }

  Future<void> applyOnlyUpdate(Map<String, dynamic>? state) async {
    final parsed = _normalizeState(state);
    if (parsed == null) return;
    if (_shouldIgnoreRemoteUpdate(parsed)) return;
    onLocalStateUpdate(parsed);
    if (!_isOwnWriteEcho(parsed)) {
      await _applyState(parsed);
    } else {
      _refreshSessionFromState(parsed);
    }
  }

  void startRemoteSync() {
    _restartRemotePollTimer();
    unawaited(_pollRemoteState());
    unawaited(RoomBgmMixer.instance.attach());
  }

  void _restartRemotePollTimer() {
    _viewerPollTimer?.cancel();
    final idle = session.value?.isActive != true;
    final interval =
        idle ? _viewerPollIntervalIdle : _viewerPollIntervalActive;
    _viewerPollTimer = Timer.periodic(interval, (_) {
      unawaited(_pollRemoteState());
      final wantIdle = session.value?.isActive != true;
      final want = wantIdle
          ? _viewerPollIntervalIdle
          : _viewerPollIntervalActive;
      if (want != interval) {
        _restartRemotePollTimer();
      }
    });
  }

  void stopRemotePoll() {
    _viewerPollTimer?.cancel();
    _viewerPollTimer = null;
  }

  void _refreshSessionFromState(Map<String, dynamic>? raw) {
    final next = RoomSharedAudioSession.fromRoomState(raw);
    if (next != null) {
      session.value = next;
      if (!_volumeDragActive &&
          (effectiveVolume.value - next.volume).abs() >= 0.015) {
        playbackVolume.value = next.volume;
        effectiveVolume.value = next.volume;
      }
      if (!next.isPlaying) {
        playbackPosition.value = next.timestamp;
      }
      if (next.duration > 1) playbackDuration.value = next.duration;
    }
  }

  Map<String, dynamic>? _normalizeState(Map<String, dynamic>? state) {
    if (state == null) return null;
    return Map<String, dynamic>.from(state);
  }

  Map<String, dynamic>? _withLateJoinExtrapolation(
    Map<String, dynamic>? state,
  ) {
    final map = _normalizeState(state);
    if (map == null) return null;
    if (map['status']?.toString() != 'playing') return map;
    if (map['is_active'] != true) return map;
    final updatedAt = DateTime.tryParse(map['updated_at']?.toString() ?? '');
    if (updatedAt == null) return map;
    final base = (map['timestamp'] as num?)?.toDouble() ?? 0;
    final ageSec =
        DateTime.now().toUtc().difference(updatedAt.toUtc()).inMilliseconds /
        1000.0;
    if (ageSec <= 0) return map;
    map['timestamp'] = base + ageSec.clamp(0.0, _lateJoinExtrapolateCapSeconds);
    return map;
  }

  Map<String, dynamic> _enrichTimestamp(Map<String, dynamic> state) {
    final enriched = Map<String, dynamic>.from(state);
    final ts = (enriched['timestamp'] as num?)?.toDouble() ?? 0;
    enriched['timestamp_ms'] = (ts * 1000).round();
    return enriched;
  }

  bool _isHeartbeat(Map<String, dynamic> state) {
    return state['sync_kind']?.toString() == 'heartbeat';
  }

  bool _isNewerUpdatedAt(String? remoteAt) {
    if (remoteAt == null) return true;
    if (_lastAppliedControlUpdatedAt == null) return true;
    return remoteAt.compareTo(_lastAppliedControlUpdatedAt!) >= 0;
  }

  bool _shouldIgnoreRemoteUpdate(Map<String, dynamic> state) {
    if (isController) return false;
    final syncKind = state['sync_kind']?.toString() ?? 'control';
    if (syncKind == 'control' ||
        syncKind == 'seek' ||
        syncKind == 'volume' ||
        syncKind == 'track_swap') {
      return false;
    }
    final updatedAt = state['updated_at']?.toString();
    final next = RoomSharedAudioSession.fromRoomState(state);
    final current = session.value;
    if (next != null &&
        next.isActive &&
        (current == null ||
            !current.isActive ||
            current.audioUrl != next.audioUrl)) {
      return false;
    }
    if (updatedAt != null &&
        _lastAppliedControlUpdatedAt != null &&
        updatedAt.compareTo(_lastAppliedControlUpdatedAt!) < 0) {
      return true;
    }
    if (next == null || current == null) {
      return _isHeartbeat(state);
    }
    if (current.audioUrl != next.audioUrl) return false;
    if (current.status != next.status) return false;
    if (_isHeartbeat(state)) return true;
    if (updatedAt != null &&
        updatedAt == _lastAppliedUpdatedAt &&
        (next.timestamp - _lastSyncedRemoteTimestamp).abs() < 0.25) {
      return true;
    }
    return false;
  }

  bool _isOwnWriteEcho(Map<String, dynamic>? state) {
    final me = currentUserId();
    final starter = state?['started_by']?.toString();
    final remoteAt = state?['updated_at']?.toString();
    if (me == null ||
        starter == null ||
        remoteAt == null ||
        _lastLocalUpdatedAt == null) {
      return false;
    }
    return me == starter && remoteAt == _lastLocalUpdatedAt;
  }

  Map<String, dynamic> _withSyncKind(
    Map<String, dynamic> state,
    String syncKind,
  ) {
    return _enrichTimestamp(
      Map<String, dynamic>.from(state)..['sync_kind'] = syncKind,
    );
  }

  Future<String?> _ensureMixPublish() async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) return 'Microphone permission is needed to play music';
    if (!OrbitVoiceSessionService.canPublishNow) {
      if (!canManageRoom()) return 'Sit on a mic seat to play music';
      final granted = await _holdManagerBgmGrant(true);
      if (!granted) return 'Could not start room music';
      OrbitVoiceSessionService.setBgmManagerGrant(true);
    }
    final published = await OrbitVoiceSessionService.setBgmMixActive(true);
    if (!published) {
      await _holdManagerBgmGrant(false);
      OrbitVoiceSessionService.setBgmManagerGrant(false);
      return 'Could not publish room music';
    }
    return null;
  }

  Future<bool> _holdManagerBgmGrant(bool active) async {
    if (!AppConstants.useRealtimeGateway) return active ? false : true;
    if (!canManageRoom()) return !active;
    try {
      final ack = await RoomRealtimeSocket.instance.setBgmPublish(
        roomId: roomId,
        active: active,
      );
      return ack != null && ack['ok'] == true;
    } catch (e) {
      debugPrint('[RoomSharedAudio] bgm grant failed: $e');
      return false;
    }
  }

  Future<bool> _waitMixerReady({required bool remote}) async {
    final waitMs = remote ? 8000 : 1500;
    final deadline = DateTime.now().add(Duration(milliseconds: waitMs));
    while (DateTime.now().isBefore(deadline)) {
      if (!await RoomBgmMixer.instance.isActive()) return false;
      if (await RoomBgmMixer.instance.position() > 0.02) return true;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return RoomBgmMixer.instance.isActive();
  }

  Future<void> _stopMixer() async {
    _mixing = false;
    _localPlayPath = null;
    _stopPositionTimer();
    await RoomBgmMixer.instance.stop();
    await OrbitVoiceSessionService.setBgmMixActive(false);
    await _holdManagerBgmGrant(false);
  }

  Future<bool> _startMixer(String path, {double seek = 0}) async {
    final fail = await _ensureMixPublish();
    if (fail != null) {
      _lastMixError = fail;
      return false;
    }
    await RoomBgmMixer.instance.setVolume(playbackVolume.value);
    final playPath = path.startsWith('http')
        ? MediaUrlUtil.cdnFetchUrl(path)
        : path;
    final ok = await RoomBgmMixer.instance.start(
      playPath,
      seekMs: (seek * 1000).round(),
    );
    if (!ok) {
      await OrbitVoiceSessionService.setBgmMixActive(false);
      await _holdManagerBgmGrant(false);
      _lastMixError = 'Could not play this song';
      return false;
    }
    final ready = await _waitMixerReady(remote: path.startsWith('http'));
    if (!ready) {
      await RoomBgmMixer.instance.stop();
      await OrbitVoiceSessionService.setBgmMixActive(false);
      await _holdManagerBgmGrant(false);
      _lastMixError = 'Could not play this song';
      return false;
    }
    _localPlayPath = path;
    _mixing = true;
    _resetNaturalCompleteGuards();
    final dur = await RoomBgmMixer.instance.duration();
    if (dur > 1) playbackDuration.value = dur;
    _startPositionTimer();
    return true;
  }

  void _startPositionTimer() {
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      unawaited(_tickPosition());
    });
  }

  void _stopPositionTimer() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  Future<void> _tickPosition() async {
    if (_halted) return;
    if (_mixing) {
      final seconds = await RoomBgmMixer.instance.position();
      if (playbackDuration.value <= 1) {
        final mixedDur = await RoomBgmMixer.instance.duration();
        if (mixedDur > 1) playbackDuration.value = mixedDur;
      }
      final knownDur = playbackDuration.value > 1
          ? playbackDuration.value
          : (session.value?.duration ?? 0);
      playbackPosition.value =
          knownDur > 1 ? seconds.clamp(0.0, knownDur) : seconds;
      _maybeFireNearEndComplete(playbackPosition.value);
      return;
    }
    final current = session.value;
    if (current == null || !current.isActive || !current.isPlaying) return;
    final next = playbackPosition.value + 0.25;
    final dur = playbackDuration.value > 1 ? playbackDuration.value : current.duration;
    playbackPosition.value = dur > 1 ? next.clamp(0.0, dur) : next;
  }

  /// Host: start from device file immediately. Viewers hear it on the mic.
  Future<void> playLocalFile({
    required String localPath,
    required String title,
    double duration = 0,
  }) async {
    final me = currentUserId();
    if (me == null || !canManageRoom()) {
      throw Exception('Only the host or a room admin can play music');
    }
    final replacing = session.value?.isActive == true && isUploader;
    if (!canAdd && !replacing) {
      throw Exception('Room audio is already playing. Ask the person who started it to stop first.');
    }

    await runWithoutNaturalComplete(() async {
      final ok = await _startMixer(localPath);
      if (!ok) {
        throw Exception(_lastMixError ?? 'Could not play room music');
      }
      if (duration > 1) playbackDuration.value = duration;
      playbackPosition.value = 0;
    });

    _stopHeartbeatTimer();
    final newState = _withSyncKind({
      'is_active': true,
      'audio_url': mixedAudioUrl,
      'title': title,
      'status': 'playing',
      'timestamp': 0,
      'duration': duration > 1 ? duration : playbackDuration.value,
      'volume': playbackVolume.value.clamp(0.0, 1.0),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'started_by': me,
      'started_by_name': currentUsername(),
    }, 'control');
    session.value = RoomSharedAudioSession.fromRoomState(newState);
    await _persistState(
      newState,
      updateSession: false,
      broadcast: true,
      immediateDb: true,
    );
    _startHeartbeatTimer();
  }

  /// CDN URL is optional now — hearing no longer depends on it. Still stored
  /// so older clients that download the file keep working.
  Future<void> publishRemoteUrl({
    required String audioUrl,
    required String title,
    double duration = 0,
  }) async {
    final me = currentUserId();
    if (me == null || !canManageRoom()) return;

    final pos = await _currentSeconds();
    final dur = duration > 1
        ? duration
        : (playbackDuration.value > 1
              ? playbackDuration.value
              : (session.value?.duration ?? 0));
    final playing = session.value?.isPlaying == true;

    final newState = _withSyncKind({
      'is_active': true,
      'audio_url': audioUrl.startsWith('http') ? audioUrl : mixedAudioUrl,
      'title': title,
      'status': playing ? 'playing' : 'paused',
      'timestamp': pos,
      'duration': dur,
      'volume': playbackVolume.value.clamp(0.0, 1.0),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'started_by': me,
      'started_by_name': currentUsername(),
    }, 'control');

    _lastLocalUpdatedAt = newState['updated_at'] as String?;
    session.value = RoomSharedAudioSession.fromRoomState(newState);
    await _persistState(
      newState,
      updateSession: false,
      broadcast: true,
      immediateDb: true,
    );
    if (playing) _startHeartbeatTimer();
  }

  Future<void> playAudio({
    required String audioUrl,
    required String title,
    double duration = 0,
  }) async {
    final me = currentUserId();
    if (me == null || !canManageRoom()) {
      throw Exception('Only the host or a room admin can play music');
    }
    final replacing = session.value?.isActive == true && isUploader;
    if (!canAdd && !replacing) {
      throw Exception('Room audio is already playing. Ask the person who started it to stop first.');
    }
    var trackDuration = duration;
    final source = audioUrl.startsWith('http') ? audioUrl : mixedAudioUrl;
    if (audioUrl.startsWith('http')) {
      await runWithoutNaturalComplete(() async {
        final ok = await _startMixer(audioUrl);
        if (!ok) {
          throw Exception(_lastMixError ?? 'Could not play this song');
        }
      });
      if (playbackDuration.value > 1) trackDuration = playbackDuration.value;
      playbackPosition.value = 0;
    }
    final newState = _withSyncKind({
      'is_active': true,
      'audio_url': source.startsWith('http') ? source : mixedAudioUrl,
      'title': title,
      'status': 'playing',
      'timestamp': 0,
      'duration': trackDuration,
      'volume': playbackVolume.value.clamp(0.0, 1.0),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'started_by': me,
      'started_by_name': currentUsername(),
    }, 'control');
    await _persistState(newState, updateSession: true, immediateDb: true);
    _startHeartbeatTimer();
  }

  Future<void> swapActiveTrack({
    required String audioUrl,
    required String title,
    double duration = 0,
  }) async {
    final me = currentUserId();
    if (me == null || !isUploader || session.value?.isActive != true) {
      return playAudio(audioUrl: audioUrl, title: title, duration: duration);
    }
    if (audioUrl.startsWith('http') || audioUrl.startsWith('/')) {
      await _startMixer(audioUrl);
    }
    final newState = _withSyncKind({
      'is_active': true,
      'audio_url': audioUrl.startsWith('http') ? audioUrl : mixedAudioUrl,
      'title': title,
      'status': 'playing',
      'timestamp': 0,
      'duration': duration,
      'volume': playbackVolume.value.clamp(0.0, 1.0),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'started_by': me,
      'started_by_name': currentUsername(),
    }, 'track_swap');
    _lastLocalUpdatedAt = newState['updated_at'] as String?;
    await _applyState(newState);
    await _persistState(
      newState,
      updateSession: false,
      broadcast: true,
      immediateDb: true,
    );
    _startHeartbeatTimer();
  }

  Future<void> togglePlayPause() async {
    if (!canControl || session.value == null) return;
    final current = session.value!;
    final pos = await _currentSeconds();
    final willPlay = !current.isPlaying;
    if (_mixing || isUploader) {
      if (willPlay) {
        final live = await RoomBgmMixer.instance.isActive();
        final path = _localPlayPath;
        if (!live && path != null && path.isNotEmpty) {
          final restarted = await _startMixer(path, seek: pos);
          if (!restarted) return;
        } else {
          await RoomBgmMixer.instance.resume();
        }
        _startHeartbeatTimer();
        _startPositionTimer();
      } else {
        await RoomBgmMixer.instance.pause();
        _stopHeartbeatTimer();
        _dbDebounceTimer?.cancel();
        _pendingDbState = null;
      }
    }
    final newState = _withSyncKind(
      current.toRoomState()
        ..['status'] = willPlay ? 'playing' : 'paused'
        ..['timestamp'] = pos
        ..['updated_at'] = DateTime.now().toUtc().toIso8601String(),
      'control',
    );
    await _persistState(newState, updateSession: true, immediateDb: true);
  }

  Future<void> seekTo(double seconds) async {
    if (!canControl || session.value == null) return;
    final current = session.value!;
    final max = playbackDuration.value > 0
        ? playbackDuration.value
        : (current.duration > 0 ? current.duration : seconds + 1);
    final clamped = seconds.clamp(0.0, max);
    playbackPosition.value = clamped;
    _lastSyncedRemoteTimestamp = clamped;
    _resetNaturalCompleteGuards();
    if (_mixing || isUploader) {
      unawaited(RoomBgmMixer.instance.seek(clamped));
    }
    final newState = _withSyncKind(
      current.toRoomState()
        ..['status'] = current.isPlaying ? 'playing' : 'paused'
        ..['timestamp'] = clamped
        ..['duration'] = max
        ..['updated_at'] = DateTime.now().toUtc().toIso8601String(),
      'seek',
    );
    await _persistState(
      newState,
      updateSession: true,
      immediateDb: false,
      debouncedDb: true,
    );
  }

  void beginVolumeDrag() {
    _volumeDragActive = true;
  }

  void endVolumeDrag() {
    _volumeDragActive = false;
  }

  Future<void> previewVolume(double volume) async {
    if (!canControl || session.value == null) return;
    final clamped = volume.clamp(0.0, 1.0);
    unawaited(_applyVolume(clamped));
    _scheduleLiveVolumeBroadcast(clamped);
  }

  void _scheduleLiveVolumeBroadcast(double volume) {
    _pendingLiveVolume = volume;
    final now = DateTime.now();
    final lastAt = _lastLiveVolumeBroadcastAt;
    final elapsed = lastAt == null
        ? _liveVolumeBroadcastMinInterval
        : now.difference(lastAt);
    if (elapsed >= _liveVolumeBroadcastMinInterval) {
      _liveVolumeBroadcastTimer?.cancel();
      _liveVolumeBroadcastTimer = null;
      _emitLiveVolumeBroadcast(force: false);
      return;
    }
    _liveVolumeBroadcastTimer ??= Timer(
      _liveVolumeBroadcastMinInterval - elapsed,
      () {
        _liveVolumeBroadcastTimer = null;
        _emitLiveVolumeBroadcast(force: false);
      },
    );
  }

  void _emitLiveVolumeBroadcast({required bool force}) {
    if (!canControl || session.value == null) return;
    final pending = _pendingLiveVolume;
    if (pending == null) return;
    final last = _lastBroadcastVolume;
    if (!force &&
        last != null &&
        (pending - last).abs() < _liveVolumeBroadcastMinDelta) {
      return;
    }
    _pendingLiveVolume = null;
    _lastBroadcastVolume = pending;
    _lastLiveVolumeBroadcastAt = DateTime.now();
    final current = session.value!;
    final newState = _withSyncKind(
      current.toRoomState()
        ..['volume'] = pending
        ..['timestamp'] = playbackPosition.value
        ..['updated_at'] = DateTime.now().toUtc().toIso8601String(),
      'volume',
    );
    final enriched = _enrichTimestamp(newState);
    _lastLocalUpdatedAt = enriched['updated_at'] as String?;
    onLocalStateUpdate(enriched);
    final send = broadcastState;
    if (send != null) {
      unawaited(() async {
        try {
          await send(enriched);
        } catch (e) {
          debugPrint('[RoomSharedAudio] live volume broadcast failed: $e');
        }
      }());
    }
    _scheduleDbPersist(enriched);
    if (_pendingLiveVolume != null) {
      _liveVolumeBroadcastTimer?.cancel();
      _liveVolumeBroadcastTimer = Timer(_liveVolumeBroadcastMinInterval, () {
        _liveVolumeBroadcastTimer = null;
        _emitLiveVolumeBroadcast(force: false);
      });
    }
  }

  Future<void> setVolume(double volume) async {
    if (!canControl || session.value == null) return;
    final clamped = volume.clamp(0.0, 1.0);
    _liveVolumeBroadcastTimer?.cancel();
    _liveVolumeBroadcastTimer = null;
    _pendingLiveVolume = clamped;
    _volumeDragActive = false;
    await _applyVolume(clamped);
    final current = session.value;
    if (current != null) {
      session.value = current.copyWith(volume: clamped);
      effectiveVolume.value = clamped;
    }
    _emitLiveVolumeBroadcast(force: true);
  }

  Future<void> _applyVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    playbackVolume.value = clamped;
    if (!_volumeDragActive) {
      effectiveVolume.value = clamped;
    }
    if (_mixing || isUploader) {
      await RoomBgmMixer.instance.setVolume(clamped);
    }
  }

  Future<void> stopAudio({String reason = 'manual', bool force = false}) async {
    if (!force && !canControl) return;
    final stopped = _withSyncKind(_stoppedState(), 'control');
    await runWithoutNaturalComplete(() async {
      await _persistState(stopped, updateSession: true, immediateDb: true);
      await _applyState(stopped);
    });
    _stopHeartbeatTimer();
  }

  static Future<void> stopIfCurrentUserIsUploader(String roomId) async {
    final controllers = _liveControllers.toList(growable: false);
    for (final controller in controllers) {
      if (controller.roomId != roomId) continue;
      if (!controller.isUploader) continue;
      if (controller.session.value?.isActive != true) continue;
      try {
        await controller.stopAudio(reason: 'uploader_exit', force: true);
      } catch (e) {
        debugPrint('[RoomSharedAudio] stopIfUploader failed: $e');
      }
    }
  }

  Map<String, dynamic> _stoppedState() => {
    'is_active': false,
    'audio_url': '',
    'title': '',
    'status': 'stopped',
    'timestamp': 0,
    'duration': 0,
    'volume': 1.0,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
    'started_by': null,
    'started_by_name': '',
  };

  Future<void> _flushDb(Map<String, dynamic> state) async {
    _pendingDbState = null;
    try {
      await Supabase.instance.client.rpc(
        'update_room_shared_audio_state',
        params: {'p_room_id': roomId, 'p_shared_audio_state': state},
      );
    } catch (e) {
      debugPrint('[RoomSharedAudio] persist failed: $e');
      rethrow;
    }
  }

  void _scheduleDbPersist(Map<String, dynamic> state) {
    _pendingDbState = Map<String, dynamic>.from(state);
    _dbDebounceTimer?.cancel();
    _dbDebounceTimer = Timer(_dbDebounceDuration, () {
      final pending = _pendingDbState;
      if (pending != null) {
        unawaited(_flushDb(pending));
      }
    });
  }

  Future<void> _persistState(
    Map<String, dynamic> newState, {
    bool updateSession = false,
    bool broadcast = true,
    bool immediateDb = false,
    bool debouncedDb = false,
  }) async {
    final enriched = _enrichTimestamp(newState);
    final url = enriched['audio_url']?.toString() ?? '';
    if (url.startsWith('local:')) {
      if (updateSession) {
        session.value = RoomSharedAudioSession(
          isActive: enriched['is_active'] == true,
          audioUrl: url,
          title: enriched['title']?.toString() ?? 'Audio',
          status: enriched['status']?.toString() ?? 'paused',
          timestamp: (enriched['timestamp'] as num?)?.toDouble() ?? 0,
          duration: (enriched['duration'] as num?)?.toDouble() ?? 0,
          volume: RoomSharedAudioSession.normalizeVolume(enriched['volume']),
          startedBy: enriched['started_by']?.toString(),
          startedByName: enriched['started_by_name']?.toString(),
          updatedAt: enriched['updated_at']?.toString(),
        );
      }
      return;
    }

    _lastLocalUpdatedAt = enriched['updated_at'] as String?;
    onLocalStateUpdate(enriched);
    if (updateSession) {
      _refreshSessionFromState(enriched);
    }

    if (broadcast) {
      final send = broadcastState;
      if (send != null) {
        try {
          await send(enriched);
        } catch (e) {
          debugPrint('[RoomSharedAudio] broadcast failed: $e');
        }
      }
    }

    if (immediateDb) {
      _dbDebounceTimer?.cancel();
      _pendingDbState = null;
      await _flushDb(enriched);
    } else if (debouncedDb) {
      _scheduleDbPersist(enriched);
    }
  }

  Future<void> _pollRemoteState() async {
    if (isUploader) return;
    try {
      final res = await Supabase.instance.client
          .from('rooms')
          .select('shared_audio_state')
          .eq('id', roomId)
          .maybeSingle();
      final raw = res?['shared_audio_state'];
      if (raw is Map) {
        await applyOnlyUpdate(Map<String, dynamic>.from(raw));
      }
    } catch (e) {
      debugPrint('[RoomSharedAudio] poll failed: $e');
    }
  }

  void _markRemoteApplied(Map<String, dynamic>? stateMap, bool isControl) {
    final updatedAt = stateMap?['updated_at']?.toString();
    if (updatedAt != null) {
      _lastAppliedUpdatedAt = updatedAt;
      if (isControl && _isNewerUpdatedAt(updatedAt)) {
        _lastAppliedControlUpdatedAt = updatedAt;
      }
    }
  }

  Future<void> _applyState(Map<String, dynamic>? raw) async {
    if (_halted) return;
    if (_applying) {
      _pendingState = raw == null ? null : Map<String, dynamic>.from(raw);
      return;
    }
    _applying = true;
    try {
      final stateMap = raw == null ? null : Map<String, dynamic>.from(raw);
      final next = RoomSharedAudioSession.fromRoomState(stateMap);
      final syncKind = stateMap?['sync_kind']?.toString() ?? 'control';
      final isSeek = syncKind == 'seek';
      final isControl = syncKind == 'control' || isSeek;

      if (next == null) {
        _stopHeartbeatTimer();
        if (_mixing) await _stopMixer();
        _resetNaturalCompleteGuards();
        _markRemoteApplied(stateMap, isControl);
        _lastSyncedRemoteTimestamp = 0;
        _lastAppliedControlUpdatedAt = null;
        session.value = null;
        playbackPosition.value = 0;
        playbackDuration.value = 0;
        playbackVolume.value = 1.0;
        effectiveVolume.value = 1.0;
        return;
      }

      final isVolume = syncKind == 'volume';
      final isTrackSwap = syncKind == 'track_swap';
      _markRemoteApplied(stateMap, isControl || isTrackSwap);

      if (isVolume) {
        if (!_volumeDragActive) {
          final current = session.value;
          if (current != null) {
            session.value = current.copyWith(volume: next.volume);
          } else {
            session.value = next;
          }
          await _applyVolume(next.volume);
        }
        return;
      }

      session.value = next;
      if (!_volumeDragActive) {
        playbackVolume.value = next.volume;
        effectiveVolume.value = next.volume;
      }
      if (next.duration > 1) playbackDuration.value = next.duration;
      playbackPosition.value = next.timestamp;
      _lastSyncedRemoteTimestamp = next.timestamp;

      // Viewers never play a file. They already hear the mixed mic.
      if (!_mixing && !isUploader) {
        if (next.isPlaying) {
          _startPositionTimer();
        } else {
          _stopPositionTimer();
        }
        return;
      }

      if (isUploader || _mixing) {
        if (isTrackSwap) return;
        if (_mixing) {
          await RoomBgmMixer.instance.setVolume(next.volume);
          if (next.isPlaying) {
            await RoomBgmMixer.instance.resume();
            _startHeartbeatTimer();
            _startPositionTimer();
          } else {
            await RoomBgmMixer.instance.pause();
            _stopHeartbeatTimer();
          }
          if (isSeek) {
            await RoomBgmMixer.instance.seek(next.timestamp);
          }
        }
      }
    } catch (e) {
      debugPrint('[RoomSharedAudio] apply failed: $e');
    } finally {
      _applying = false;
      final pending = _pendingState;
      _pendingState = null;
      if (pending != null) {
        unawaited(_applyState(pending));
      }
    }
  }

  Future<double> _currentSeconds() async {
    if (_mixing) return RoomBgmMixer.instance.position();
    return playbackPosition.value;
  }

  void _startHeartbeatTimer() {
    _stopHeartbeatTimer();
    if (!isUploader) return;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (session.value == null || !session.value!.isActive) return;
      if (!session.value!.isPlaying) return;
      final pos = await _currentSeconds();
      final current = session.value!;
      final heartbeat = _withSyncKind(
        current.toRoomState()
          ..['status'] = 'playing'
          ..['timestamp'] = pos
          ..['duration'] = playbackDuration.value > 0
              ? playbackDuration.value
              : current.duration
          ..['updated_at'] = DateTime.now().toUtc().toIso8601String(),
        'heartbeat',
      );
      try {
        await _persistState(heartbeat, broadcast: true, immediateDb: true);
        if (!OrbitVoiceSessionService.canPublishNow) {
          unawaited(_holdManagerBgmGrant(true));
        }
      } catch (_) {}
    });
  }

  void _stopHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> dispose() async {
    _halted = true;
    _liveControllers.remove(this);
    _stopHeartbeatTimer();
    stopRemotePoll();
    _dbDebounceTimer?.cancel();
    _liveVolumeBroadcastTimer?.cancel();
    await _mixerEvents?.cancel();
    await _stopMixer();
    session.dispose();
    playbackPosition.dispose();
    playbackDuration.dispose();
    playbackVolume.dispose();
    effectiveVolume.dispose();
  }
}
