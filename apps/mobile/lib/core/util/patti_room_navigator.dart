import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/active_room_provider.dart';
import 'package:sk_live/core/providers/home_rooms_pagination_provider.dart';
import 'package:sk_live/core/router/app_router.dart';
import 'package:sk_live/features/home/services/room_lock_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PattiRoomNavigator {
  PattiRoomNavigator._();

  static String? _normalizeRoomId(String? roomId) {
    final id = roomId?.trim() ?? '';
    if (id.isEmpty || id == 'null' || id == 'undefined') return null;
    return id;
  }

  /// Resolve a joinable room map for world/global patti taps.
  static Future<Map<String, dynamic>?> fetchRoom(String roomId) async {
    final id = _normalizeRoomId(roomId);
    if (id == null) return null;
    final client = Supabase.instance.client;

    // Prefer the same active listing surface Hot uses.
    try {
      final active = await client
          .from('active_rooms_with_rankings')
          .select(roomListColumns)
          .eq('id', id)
          .maybeSingle();
      if (active != null) return Map<String, dynamic>.from(active);
    } catch (_) {}

    try {
      final row = await client
          .from('rooms')
          .select(
            '*, host:host_id(username, avatar_url, short_id, country_code)',
          )
          .eq('id', id)
          .maybeSingle();
      if (row == null) return null;
      final room = Map<String, dynamic>.from(row);
      final host = room['host'];
      if (host is Map) {
        room['host_name'] = host['username'] ?? room['host_name'];
        room['host_avatar'] = host['avatar_url'] ?? room['host_avatar'];
        room['host_country_code'] =
            host['country_code'] ?? room['host_country_code'];
      }
      return room;
    } catch (_) {
      return null;
    }
  }

  /// World lucky-bag tap: bag row is source of truth for [room_id].
  static Future<String?> roomIdForLuckyBag(String bagId) async {
    final id = bagId.trim();
    if (id.isEmpty || id == 'null') return null;
    try {
      final row = await Supabase.instance.client
          .from('lucky_bags')
          .select('room_id')
          .eq('id', id)
          .maybeSingle();
      return _normalizeRoomId(row?['room_id']?.toString());
    } catch (_) {
      return null;
    }
  }

  static Future<void> openRoom(
    BuildContext context,
    String? roomId, {
    WidgetRef? ref,
  }) async {
    final id = _normalizeRoomId(roomId);
    if (id == null) {
      _snack(context, 'Room not available');
      return;
    }

    if (ref != null) {
      final liveId = ref.read(currentLiveRoomIdProvider)?.toString();
      if (liveId != null && liveId == id) {
        _snack(context, 'Already in this room');
        return;
      }
    }

    try {
      final room = await fetchRoom(id);
      if (!context.mounted) return;
      if (room == null) {
        _snack(context, 'Room not found');
        return;
      }

      final navCtx = AppRouter.navigatorKey.currentContext ?? context;
      await openRoomLive(navCtx, Map<String, dynamic>.from(room));
    } catch (_) {
      if (context.mounted) {
        _snack(context, 'Could not open room');
      }
    }
  }

  static Future<void> openLuckyBagRoom(
    BuildContext context, {
    required String bagId,
    String? roomIdHint,
    WidgetRef? ref,
  }) async {
    var roomId = _normalizeRoomId(roomIdHint);
    roomId ??= await roomIdForLuckyBag(bagId);
    if (!context.mounted) return;
    await openRoom(context, roomId, ref: ref);
  }

  static void _snack(BuildContext context, String message) {
    final messenger =
        ScaffoldMessenger.maybeOf(
          AppRouter.navigatorKey.currentContext ?? context,
        ) ??
        ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }
}
