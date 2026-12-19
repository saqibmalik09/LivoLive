import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/models/global_flying_message.dart';
import 'package:sk_live/core/providers/auth_provider.dart';
import 'package:sk_live/core/providers/suppress_global_patti_provider.dart';
import 'package:sk_live/core/services/patti_playback_gate.dart';
import 'package:sk_live/core/util/app_constants.dart';
import 'package:sk_live/features/home/services/room_realtime_socket.dart';

class GlobalFlyingMessageState {
  const GlobalFlyingMessageState({this.current});

  final GlobalFlyingMessage? current;
}

class GlobalFlyingMessageController extends Notifier<GlobalFlyingMessageState> {
  static const _queueCap = 12;

  final List<GlobalFlyingMessage> _queue = [];
  final Set<String> _seenIds = {};
  bool _subscribed = false;
  bool _holdingOrWaiting = false;
  String? _gateToken;

  @override
  GlobalFlyingMessageState build() {
    ref.onDispose(_unsubscribe);

    ref.listen(authStateProvider, (previous, next) {
      final hadSession = previous?.value?.session != null;
      final hasSession = next.value?.session != null;
      if (!hadSession && hasSession) {
        _subscribe();
      } else if (hadSession && !hasSession) {
        _reset();
      }
    });

    if (ref.watch(authStateProvider).value?.session != null) {
      Future.microtask(_subscribe);
    }

    return const GlobalFlyingMessageState();
  }

  void _reset() {
    _unsubscribe();
    _queue.clear();
    _seenIds.clear();
    _holdingOrWaiting = false;
    final token = _gateToken;
    _gateToken = null;
    if (token != null) {
      ref.read(pattiPlaybackGateProvider.notifier).release(token);
    }
    state = const GlobalFlyingMessageState();
  }

  void _subscribe() {
    if (_subscribed || !AppConstants.useRealtimeGateway) return;
    if (Supabase.instance.client.auth.currentSession == null) return;

    _subscribed = true;
    final socket = RoomRealtimeSocket.instance;
    socket.onGlobalFlyingMessage = (data) {
      try {
        final item = GlobalFlyingMessage.fromJson(data);
        if (item.id.isEmpty || item.content.isEmpty) return;
        enqueue(item);
      } catch (e) {
        debugPrint('GlobalFlyingMessage gateway parse error: $e');
      }
    };
    unawaited(
      socket.ensureConnected().catchError((Object e) {
        debugPrint('GlobalFlyingMessage gateway connect: $e');
      }),
    );
  }

  void _unsubscribe() {
    if (RoomRealtimeSocket.instance.onGlobalFlyingMessage != null) {
      RoomRealtimeSocket.instance.onGlobalFlyingMessage = null;
    }
    _subscribed = false;
  }

  void enqueue(GlobalFlyingMessage item) {
    if (ref.read(suppressGlobalPattiProvider)) return;
    if (item.id.isNotEmpty && _seenIds.contains(item.id)) return;
    if (item.id.isNotEmpty) {
      _seenIds.add(item.id);
      while (_seenIds.length > 120) {
        _seenIds.remove(_seenIds.first);
      }
    }

    if (!_holdingOrWaiting && state.current == null) {
      unawaited(_present(item));
    } else {
      if (_queue.length >= _queueCap) _queue.removeAt(0);
      _queue.add(item);
    }
  }

  Future<void> _present(GlobalFlyingMessage item) async {
    _holdingOrWaiting = true;
    final gate = ref.read(pattiPlaybackGateProvider.notifier);
    late final String token;
    try {
      token = await gate.acquire(PattiKind.flyingMessage);
    } catch (_) {
      _holdingOrWaiting = false;
      return;
    }
    _gateToken = token;
    state = GlobalFlyingMessageState(current: item);
  }

  void onFinished() {
    final token = _gateToken;
    _gateToken = null;
    state = const GlobalFlyingMessageState();
    _holdingOrWaiting = false;
    if (token != null) {
      ref.read(pattiPlaybackGateProvider.notifier).release(token);
    }
    if (_queue.isNotEmpty) {
      unawaited(_present(_queue.removeAt(0)));
    }
  }
}

final globalFlyingMessageControllerProvider =
    NotifierProvider<GlobalFlyingMessageController, GlobalFlyingMessageState>(
      GlobalFlyingMessageController.new,
    );
