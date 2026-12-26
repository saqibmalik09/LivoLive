import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'live_music_file_cache.dart';

class LiveMusicLibraryTrack {
  const LiveMusicLibraryTrack({
    required this.id,
    required this.title,
    required this.url,
    required this.durationMs,
  });

  final String id;
  final String title;
  final String url;
  final int durationMs;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'duration_ms': durationMs,
  };

  static LiveMusicLibraryTrack? fromJson(Map<String, dynamic> map) {
    final url = map['url']?.toString() ?? map['file_url']?.toString() ?? '';
    if (!url.startsWith('http')) return null;
    return LiveMusicLibraryTrack(
      id: map['id']?.toString() ?? url,
      title: (map['title']?.toString() ?? 'Song').trim().isEmpty
          ? 'Song'
          : map['title'].toString(),
      url: url,
      durationMs: (map['duration_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Shared library for the Music sheet. Serves the last good list immediately,
/// refreshes in the background, and keeps that list when the network fails.
class LiveMusicLibraryStore {
  LiveMusicLibraryStore._();

  static const _prefsKey = 'live_music_catalog_v1';
  static const _freshMs = 60000;
  static const _retryMs = 5000;
  static const _prefetch = 16;

  static final ValueNotifier<List<LiveMusicLibraryTrack>> tracks =
      ValueNotifier(const []);

  static int _loadedAt = 0;
  static int _failedAt = 0;
  static Future<void>? _inflight;
  static bool _hydrated = false;
  static bool lastFailed = false;

  static Future<void> load({bool force = false}) {
    return _inflight ??= _load(force: force).whenComplete(() {
      _inflight = null;
    });
  }

  static Future<void> _load({required bool force}) async {
    await _hydrate();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && tracks.value.isNotEmpty && now - _loadedAt < _freshMs) {
      _prefetchHead(tracks.value);
      return;
    }
    if (!force && tracks.value.isEmpty && now - _failedAt < _retryMs) return;

    try {
      final fresh = await _fetch();
      tracks.value = fresh;
      _loadedAt = DateTime.now().millisecondsSinceEpoch;
      _failedAt = 0;
      lastFailed = false;
      unawaited(_persist(fresh));
      _prefetchHead(fresh);
    } catch (e) {
      _failedAt = DateTime.now().millisecondsSinceEpoch;
      lastFailed = true;
      debugPrint('[LiveMusicLibrary] $e');
    }
  }

  static Future<List<LiveMusicLibraryTrack>> _fetch() async {
    final client = Supabase.instance.client;
    try {
      final rows = await client.rpc('live_music_catalog');
      return _parse(rows);
    } catch (_) {
      final rows = await client
          .from('live_music_tracks')
          .select('id, title, file_url, duration_ms')
          .eq('status', 1)
          .order('sort_order')
          .order('id')
          .limit(200);
      return _parse(rows);
    }
  }

  static List<LiveMusicLibraryTrack> _parse(dynamic rows) {
    final out = <LiveMusicLibraryTrack>[];
    if (rows is! List) return out;
    for (final row in rows) {
      if (row is! Map) continue;
      final track = LiveMusicLibraryTrack.fromJson(
        Map<String, dynamic>.from(row),
      );
      if (track != null) out.add(track);
      if (out.length >= 200) break;
    }
    return out;
  }

  static Future<void> _hydrate() async {
    if (_hydrated) return;
    _hydrated = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      final parsed = _parse(decoded);
      if (parsed.isNotEmpty && tracks.value.isEmpty) {
        tracks.value = parsed;
      }
    } catch (e) {
      debugPrint('[LiveMusicLibrary] cache read failed: $e');
    }
  }

  static Future<void> _persist(List<LiveMusicLibraryTrack> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(list.map((t) => t.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[LiveMusicLibrary] cache write failed: $e');
    }
  }

  static void _prefetchHead(List<LiveMusicLibraryTrack> list) {
    final n = list.length < _prefetch ? list.length : _prefetch;
    for (var i = 0; i < n; i++) {
      unawaited(LiveMusicFileCache.prefetch(list[i].url));
    }
  }
}
