import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sk_live/core/util/media_url_util.dart';

/// Disk cache for dashboard library songs. A hit plays from the file;
/// a miss streams the URL and fills the cache for the next tap.
class LiveMusicFileCache {
  LiveMusicFileCache._();

  static const int _maxBytes = 20 * 1024 * 1024;
  static const int _maxFiles = 24;
  static const Duration _timeout = Duration(seconds: 20);

  static final Map<String, Future<String?>> _inflight = {};
  static int _activeDownloads = 0;
  static final List<Completer<void>> _waiters = [];

  static Future<String?> cachedPath(String url) async {
    final file = await _fileFor(url);
    if (file == null) return null;
    if (await file.exists() && await file.length() > 0) return file.path;
    return null;
  }

  static Future<void> prefetch(String url) async {
    await ensure(url);
  }

  static Future<String?> ensure(String url) {
    final key = url.trim();
    if (!key.startsWith('http')) return Future<String?>.value(null);
    return _inflight.putIfAbsent(key, () async {
      try {
        final hit = await cachedPath(key);
        if (hit != null) return hit;
        await _acquireSlot();
        try {
          return await _download(key);
        } finally {
          _releaseSlot();
        }
      } catch (e) {
        debugPrint('[LiveMusicCache] $e');
        return null;
      } finally {
        _inflight.remove(key);
      }
    });
  }

  static Future<void> _acquireSlot() async {
    if (_activeDownloads < 2) {
      _activeDownloads++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
    _activeDownloads++;
  }

  static void _releaseSlot() {
    _activeDownloads = (_activeDownloads - 1).clamp(0, 2);
    if (_waiters.isEmpty) return;
    _waiters.removeAt(0).complete();
  }

  static Future<File?> _fileFor(String url) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http')) return null;
    final dir = await getTemporaryDirectory();
    final folder = Directory('${dir.path}/live_music');
    if (!await folder.exists()) await folder.create(recursive: true);
    final name = base64Url.encode(utf8.encode(trimmed)).replaceAll('=', '');
    final safe = name.length > 80 ? name.substring(0, 80) : name;
    return File('${folder.path}/$safe.audio');
  }

  static Future<String?> _download(String url) async {
    final dest = await _fileFor(url);
    if (dest == null) return null;
    final fetch = MediaUrlUtil.cdnFetchUrl(url);
    final client = HttpClient()..connectionTimeout = _timeout;
    final tmp = File('${dest.path}.part');
    try {
      final request = await client.getUrl(Uri.parse(fetch)).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) return null;
      final sink = tmp.openWrite();
      var total = 0;
      try {
        await for (final chunk in response.timeout(_timeout)) {
          total += chunk.length;
          if (total > _maxBytes) {
            await sink.close();
            if (await tmp.exists()) await tmp.delete();
            return null;
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      if (total <= 0) {
        if (await tmp.exists()) await tmp.delete();
        return null;
      }
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
      unawaited(_trim(dest.parent));
      return dest.path;
    } catch (e) {
      debugPrint('[LiveMusicCache] download failed: $e');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _trim(Directory folder) async {
    try {
      final files = await folder
          .list()
          .where((e) => e is File && e.path.endsWith('.audio'))
          .cast<File>()
          .toList();
      if (files.length <= _maxFiles) return;
      final stamped = <({File file, DateTime modified})>[];
      for (final file in files) {
        stamped.add((file: file, modified: (await file.stat()).modified));
      }
      stamped.sort((a, b) => a.modified.compareTo(b.modified));
      final ordered = stamped.map((e) => e.file).toList(growable: false);
      final drop = files.length - _maxFiles;
      for (var i = 0; i < drop; i++) {
        try {
          await ordered[i].delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}
