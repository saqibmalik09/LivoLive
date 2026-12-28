import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sk_live/core/util/vip_name_color.dart';

class UserVipIdentity {
  const UserVipIdentity({required this.vipLevel, this.vipUntil});

  final int vipLevel;
  final DateTime? vipUntil;
}

class _VipSlot {
  _VipSlot(this.value, this.at);

  final UserVipIdentity value;
  final DateTime at;
}

/// Batched VIP identity lookups so painting many names does not query once
/// per row. Bounded cache, short TTL, one in-flight read per user.
class UserVipLevelCache {
  UserVipLevelCache._();

  static const Duration _ttl = Duration(minutes: 10);
  static const int _batchCap = 40;
  static const int _cacheCap = 400;

  static final Map<String, _VipSlot> _users = {};
  static final Set<String> _pending = {};
  static final Map<String, List<Completer<UserVipIdentity>>> _wait = {};
  static Timer? _flush;

  static void remember({
    required String userId,
    required int vipLevel,
    DateTime? vipUntil,
  }) {
    if (userId.isEmpty) return;
    _users[userId] = _VipSlot(
      UserVipIdentity(vipLevel: vipLevel, vipUntil: vipUntil),
      DateTime.now(),
    );
    _trim();
  }

  static void rememberMap(Map<String, dynamic>? user) {
    if (user == null) return;
    final id = user['id']?.toString() ?? user['user_id']?.toString() ?? '';
    if (id.isEmpty) return;
    if (!user.containsKey('vip_level') && !user.containsKey('vip_until')) {
      return;
    }
    remember(
      userId: id,
      vipLevel: (user['vip_level'] as num?)?.toInt() ?? 0,
      vipUntil: parseVipUntil(user['vip_until']),
    );
  }

  static void forget(String userId) {
    if (userId.isEmpty) return;
    _users.remove(userId);
    _pending.remove(userId);
  }

  static UserVipIdentity? now(String userId) {
    final slot = _users[userId];
    if (slot == null) return null;
    if (DateTime.now().difference(slot.at) > _ttl) {
      _users.remove(userId);
      return null;
    }
    return slot.value;
  }

  static Future<UserVipIdentity> forUser(String userId) {
    final hit = now(userId);
    if (hit != null) return Future.value(hit);
    final waiter = Completer<UserVipIdentity>();
    (_wait[userId] ??= []).add(waiter);
    _pending.add(userId);
    _arm();
    return waiter.future;
  }

  static void _arm() {
    _flush ??= Timer(const Duration(milliseconds: 16), _flushPending);
  }

  static Future<void> _flushPending() async {
    _flush = null;
    if (_pending.isEmpty) return;
    final ids = _pending.take(_batchCap).toList(growable: false);
    _pending.removeAll(ids);
    if (_pending.isNotEmpty) _arm();

    final resolved = <String, UserVipIdentity>{};
    try {
      final rows = await Supabase.instance.client
          .from('users')
          .select('id, vip_level, vip_until')
          .inFilter('id', ids);
      for (final row in rows as List) {
        final map = Map<String, dynamic>.from(row as Map);
        final id = map['id']?.toString();
        if (id == null || id.isEmpty) continue;
        final identity = UserVipIdentity(
          vipLevel: (map['vip_level'] as num?)?.toInt() ?? 0,
          vipUntil: parseVipUntil(map['vip_until']),
        );
        resolved[id] = identity;
        remember(
          userId: id,
          vipLevel: identity.vipLevel,
          vipUntil: identity.vipUntil,
        );
      }
    } catch (_) {
      // Keep default names if the lookup fails; do not retry this paint.
    }

    const fallback = UserVipIdentity(vipLevel: 0);
    for (final id in ids) {
      final identity = resolved[id] ?? now(id) ?? fallback;
      final waiters = _wait.remove(id);
      if (waiters == null) continue;
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete(identity);
      }
    }
  }

  static void _trim() {
    if (_users.length <= _cacheCap) return;
    final overflow = _users.length - _cacheCap;
    final keys = _users.keys.take(overflow).toList(growable: false);
    for (final key in keys) {
      _users.remove(key);
    }
  }
}
