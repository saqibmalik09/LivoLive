import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/models/global_flying_message.dart';
import 'package:sk_live/core/providers/auth_provider.dart';
import 'package:sk_live/core/providers/suppress_global_patti_provider.dart';
import 'package:sk_live/core/providers/world_patti_visible_provider.dart';
import 'package:sk_live/core/services/patti_playback_gate.dart';
import 'package:sk_live/core/util/app_constants.dart';
import 'package:sk_live/features/home/services/room_realtime_socket.dart';

class GlobalFlyingMessageState {
  const GlobalFlyingMessageState({this.current, this.playSeq = 0});

  final GlobalFlyingMessage? current;
  final int playSeq;
}

class GlobalFlyingMessageController extends Notifier<GlobalFlyingMessageState> {
  static const _queueCap = 12;
  static const _repeatGap = Duration(seconds: 3);

  final List<GlobalFlyingMessage> _queue = [];
  final Set<String> _seenIds = {};
  bool _subscribed = false;
  bool _holdingOrWaiting = false;
  bool _looping = false;
  String? _gateToken;
  Timer? _repeatTimer;
  RealtimeChannel? _realtime;
  GlobalFlyingMessage? _loopItem;

  @override
  GlobalFlyingMessageState build() {
    ref.onDispose(_dispose);

    ref.listen(authStateProvider, (previous, next) {
      final hadSession = previous?.value?.session != null;
      final hasSession = next.value?.session != null;
      if (!hadSession && hasSession) {
        _subscribe();
      } else if (hadSession && !hasSession) {
        _reset();
      }
    });

    ref.listen<bool>(worldPattiVisibleProvider, (previous, next) {
      if (previous == true && next == false) {
        turnOff();
      }
    });

    if (ref.watch(authStateProvider).value?.session != null) {
      Future.microtask(_subscribe);
    }

    return const GlobalFlyingMessageState();
  }

  void _dispose() {
    _unsubscribe();
    _cancelRepeat();
  }

  void _reset() {
    _unsubscribe();
    _queue.clear();
    _seenIds.clear();
    _looping = false;
    _loopItem = null;
    _holdingOrWaiting = false;
    _cancelRepeat();
    final token = _gateToken;
    _gateToken = null;
    if (token != null) {
      ref.read(pattiPlaybackGateProvider.notifier).release(token);
    }
    state = const GlobalFlyingMessageState();
  }

  void _subscribe() {
    if (_subscribed) return;
    if (Supabase.instance.client.auth.currentSession == null) return;

    _subscribed = true;
    if (AppConstants.useRealtimeGateway) {
      final socket = RoomRealtimeSocket.instance;
      socket.onGlobalFlyingMessage = (data) {
        _accept(data);
      };
      unawaited(
        socket.ensureConnected().catchError((Object e) {
          debugPrint('GlobalFlyingMessage gateway connect: $e');
        }),
      );
    }

    // Backup path: every room receives the insert even if that room's
    // gateway socket missed the fan-out.
    try {
      _realtime = Supabase.instance.client
          .channel('global_flying_messages_world')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'global_flying_messages',
            callback: (payload) {
              _accept(Map<String, dynamic>.from(payload.newRecord));
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('GlobalFlyingMessage realtime subscribe: $e');
    }
  }

  void _unsubscribe() {
    if (RoomRealtimeSocket.instance.onGlobalFlyingMessage != null) {
      RoomRealtimeSocket.instance.onGlobalFlyingMessage = null;
    }
    final channel = _realtime;
    _realtime = null;
    if (channel != null) {
      unawaited(Supabase.instance.client.removeChannel(channel));
    }
    _subscribed = false;
  }

  void _accept(Map<String, dynamic> data) {
    try {
      final item = GlobalFlyingMessage.fromJson(data);
      if (item.id.isEmpty || item.content.isEmpty) return;
      final eventId = data['event_id']?.toString().trim() ?? '';
      enqueue(item, eventId: eventId);
    } catch (e) {
      debugPrint('GlobalFlyingMessage parse error: $e');
    }
  }

  void enqueue(GlobalFlyingMessage item, {String eventId = ''}) {
    if (!ref.read(worldPattiVisibleProvider)) return;
    if (ref.read(suppressGlobalPattiProvider)) return;
    if (_alreadySeen(item.id, eventId)) return;
    _remember(item.id, eventId);

    if (_loopItem?.id == item.id) return;

    if (!_holdingOrWaiting && state.current == null && !_looping) {
      unawaited(_present(item));
    } else {
      if (_queue.length >= _queueCap) _queue.removeAt(0);
      _queue.add(item);
    }
  }

  bool _alreadySeen(String id, String eventId) {
    if (id.isNotEmpty && _seenIds.contains(id)) return true;
    if (eventId.isNotEmpty && _seenIds.contains(eventId)) return true;
    return false;
  }

  void _remember(String id, String eventId) {
    if (id.isNotEmpty) _seenIds.add(id);
    if (eventId.isNotEmpty) _seenIds.add(eventId);
    while (_seenIds.length > 120) {
      _seenIds.remove(_seenIds.first);
    }
  }

  Future<void> _present(GlobalFlyingMessage item) async {
    if (!ref.read(worldPattiVisibleProvider)) return;
    _holdingOrWaiting = true;
    _looping = true;
    _loopItem = item;
    final gate = ref.read(pattiPlaybackGateProvider.notifier);
    late final String token;
    try {
      token = await gate.acquire(PattiKind.flyingMessage);
    } catch (_) {
      _holdingOrWaiting = false;
      _looping = false;
      _loopItem = null;
      return;
    }
    if (!ref.read(worldPattiVisibleProvider) || _loopItem?.id != item.id) {
      gate.release(token);
      _holdingOrWaiting = false;
      return;
    }
    _gateToken = token;
    state = GlobalFlyingMessageState(
      current: item,
      playSeq: state.playSeq + 1,
    );
  }

  void onFinished() {
    final token = _gateToken;
    _gateToken = null;
    state = GlobalFlyingMessageState(playSeq: state.playSeq);
    _holdingOrWaiting = false;
    if (token != null) {
      ref.read(pattiPlaybackGateProvider.notifier).release(token);
    }

    final looping = _loopItem;
    if (_looping &&
        looping != null &&
        ref.read(worldPattiVisibleProvider) &&
        !ref.read(suppressGlobalPattiProvider)) {
      _cancelRepeat();
      _repeatTimer = Timer(_repeatGap, () {
        _repeatTimer = null;
        if (!_looping || _loopItem?.id != looping.id) return;
        if (!ref.read(worldPattiVisibleProvider)) return;
        unawaited(_present(looping));
      });
      return;
    }

    _looping = false;
    _loopItem = null;
    if (_queue.isNotEmpty) {
      unawaited(_present(_queue.removeAt(0)));
    }
  }

  /// Stops the repeating world banner on this phone and plays the next one.
  void turnOff() {
    _cancelRepeat();
    _looping = false;
    _loopItem = null;
    final token = _gateToken;
    _gateToken = null;
    state = GlobalFlyingMessageState(playSeq: state.playSeq);
    _holdingOrWaiting = false;
    if (token != null) {
      ref.read(pattiPlaybackGateProvider.notifier).release(token);
    }
    if (_queue.isNotEmpty && ref.read(worldPattiVisibleProvider)) {
      unawaited(_present(_queue.removeAt(0)));
    }
  }

  void _cancelRepeat() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }
}

final globalFlyingMessageControllerProvider =
    NotifierProvider<GlobalFlyingMessageController, GlobalFlyingMessageState>(
      GlobalFlyingMessageController.new,
    );
