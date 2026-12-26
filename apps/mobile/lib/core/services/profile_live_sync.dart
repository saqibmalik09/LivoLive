import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/providers/agency_center_provider.dart';
import 'package:sk_live/core/providers/agency_ranking_provider.dart';
import 'package:sk_live/core/providers/inventory_provider.dart';
import 'package:sk_live/core/providers/profile_provider.dart';
import 'package:sk_live/core/providers/seat_wear_cache.dart';
import 'package:sk_live/core/providers/staff_provider.dart';
import 'package:sk_live/core/services/hive_cache_service.dart';
import 'package:sk_live/features/home/services/room_realtime_socket.dart';

/// Drops cached badges, frames, and role titles when a grant changes, so the
/// new agency, staff role, or equipped item shows without restarting the app.
class ProfileLiveSync {
  ProfileLiveSync._();

  static final ProfileLiveSync instance = ProfileLiveSync._();

  ProviderContainer? _container;
  String? _userId;
  RealtimeChannel? _channel;
  Timer? _debounce;
  final Set<String> _pendingUserIds = {};
  bool _gatewayBound = false;
  int _epoch = 0;

  void start(ProviderContainer container, String userId) {
    if (userId.isEmpty) return;
    _container = container;
    _bindGateway();
    if (_userId == userId && _channel != null) return;
    final epoch = ++_epoch;
    final dropExisting =
        _channel != null || (_userId != null && _userId != userId);
    _userId = userId;
    unawaited(() async {
      if (dropExisting) await _dropChannel();
      if (epoch != _epoch || _userId != userId) return;
      _subscribe(userId);
    }());
  }

  Future<void> stop() async {
    _epoch++;
    _debounce?.cancel();
    _debounce = null;
    _pendingUserIds.clear();
    _userId = null;
    await _dropChannel();
  }

  Future<void> _dropChannel() async {
    final channel = _channel;
    _channel = null;
    if (channel == null) return;
    try {
      await Supabase.instance.client.removeChannel(channel);
    } catch (e) {
      debugPrint('[ProfileLive] channel stop: $e');
    }
  }

  void noteRemoteUser(String userId) {
    if (userId.isEmpty) return;
    _schedule(userId);
  }

  void _bindGateway() {
    if (_gatewayBound) return;
    _gatewayBound = true;
    RoomRealtimeSocket.instance.addProfileListener((userId) {
      noteRemoteUser(userId);
    });
  }

  void _subscribe(String userId) {
    final client = Supabase.instance.client;
    final channel = client.channel('profile_live:$userId');
    void onChange(PostgresChangePayload payload) {
      final row = payload.newRecord.isNotEmpty
          ? payload.newRecord
          : payload.oldRecord;
      final changed =
          row['user_id']?.toString() ??
          row['owner_id']?.toString() ??
          row['id']?.toString() ??
          '';
      if (changed.isEmpty) return;
      noteRemoteUser(changed);
    }

    channel
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'agency_members',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId,
        ),
        callback: onChange,
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'business_staff',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId,
        ),
        callback: onChange,
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'user_inventory',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId,
        ),
        callback: onChange,
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'agencies',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'owner_id',
          value: userId,
        ),
        callback: onChange,
      )
      ..subscribe();
    _channel = channel;
  }

  void _schedule(String userId) {
    _pendingUserIds.add(userId);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      final ids = List<String>.from(_pendingUserIds);
      _pendingUserIds.clear();
      for (final id in ids) {
        if (id.isEmpty) continue;
        unawaited(_refresh(id));
      }
    });
  }

  Future<void> _refresh(String userId) async {
    final container = _container;
    if (container == null) return;
    try {
      SeatWearCache.forget(userId);
      await HiveCacheService.clearLiveWear(userId);
      invalidateUserInventoryCaches(container.invalidate, userId);
      container.invalidate(userAppRoleTitlesProvider(userId));
      final me = Supabase.instance.client.auth.currentUser?.id;
      if (me != null && me == userId) {
        container.invalidate(myAgencyProvider);
        container.invalidate(agencyCenterAccessProvider);
        container.invalidate(myBusinessStaffProvider);
      }
      unawaited(SeatWearCache.ensure([userId]));
    } catch (e) {
      debugPrint('[ProfileLive] refresh failed: $e');
    }
  }
}
