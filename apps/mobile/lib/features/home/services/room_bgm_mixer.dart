import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native mix-into-mic BGM. Host/DJ only — viewers never start this player.
class RoomBgmMixer {
  RoomBgmMixer._();
  static final RoomBgmMixer instance = RoomBgmMixer._();

  static const _methods = MethodChannel('com.sklive.app/room_bgm');
  static const _events = EventChannel('com.sklive.app/room_bgm_events');

  StreamSubscription<dynamic>? _eventSub;
  final _ended = StreamController<String>.broadcast();

  Stream<String> get events => _ended.stream;

  Future<void> ensureListening() async {
    _eventSub ??= _events.receiveBroadcastStream().listen(
      (event) {
        final name = event?.toString() ?? '';
        if (name.isNotEmpty && !_ended.isClosed) _ended.add(name);
      },
      onError: (Object e) => debugPrint('[RoomBgm] event error: $e'),
    );
  }

  Future<bool> attach() async {
    if (kIsWeb) return false;
    try {
      await ensureListening();
      return await _methods.invokeMethod<bool>('attach') == true;
    } catch (e) {
      debugPrint('[RoomBgm] attach failed: $e');
      return false;
    }
  }

  Future<bool> start(String path, {int seekMs = 0}) async {
    try {
      await attach();
      return await _methods.invokeMethod<bool>('start', {
            'path': path,
            'seekMs': seekMs,
          }) ==
          true;
    } catch (e) {
      debugPrint('[RoomBgm] start failed: $e');
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _methods.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> pause() async {
    try {
      await _methods.invokeMethod<void>('pause');
    } catch (_) {}
  }

  Future<void> resume() async {
    try {
      await _methods.invokeMethod<void>('resume');
    } catch (_) {}
  }

  Future<bool> seek(double seconds) async {
    try {
      return await _methods.invokeMethod<bool>('seek', {
            'ms': (seconds * 1000).round(),
          }) ==
          true;
    } catch (e) {
      debugPrint('[RoomBgm] seek failed: $e');
      return false;
    }
  }

  Future<void> setVolume(double volume) async {
    try {
      await _methods.invokeMethod<void>('setGain', {'volume': volume});
    } catch (_) {}
  }

  Future<bool> setMicMuted(bool muted) async {
    try {
      await _methods.invokeMethod<void>('setMicMuted', {'muted': muted});
      return true;
    } catch (e) {
      debugPrint('[RoomBgm] setMicMuted failed: $e');
      return false;
    }
  }

  Future<void> setLoop(bool loop) async {
    try {
      await _methods.invokeMethod<void>('setLoop', {'loop': loop});
    } catch (_) {}
  }

  Future<double> position() async {
    try {
      return (await _methods.invokeMethod<num>('position'))?.toDouble() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<double> duration() async {
    try {
      return (await _methods.invokeMethod<num>('duration'))?.toDouble() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<bool> isActive() async {
    try {
      return await _methods.invokeMethod<bool>('active') == true;
    } catch (_) {
      return false;
    }
  }
}
