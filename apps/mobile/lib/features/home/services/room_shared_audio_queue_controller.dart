import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sk_live/core/services/upload_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'device_audio_library.dart';
import 'live_music_file_cache.dart';
import 'room_bgm_mixer.dart';
import 'room_shared_audio_queue_logic.dart';
import 'room_shared_audio_sync_controller.dart';

class RoomSharedAudioQueueController {
  RoomSharedAudioQueueController({
    required this.roomId,
    required RoomSharedAudioSyncController sync,
  }) : _sync = sync {
    _sync.onNaturalComplete = _handleNaturalComplete;
    _sync.isQueueAdvancing = () => _advancing;
    _previewCompleteSub = _previewPlayer.onPlayerComplete.listen((_) {
      previewingPath.value = null;
      previewPlaying.value = false;
    });
    unawaited(
      _previewPlayer.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
            usageType: AndroidUsageType.media,
            contentType: AndroidContentType.music,
          ),
        ),
      ),
    );
    _livePreviewPlayers.add(_previewPlayer);
  }

  static final Set<AudioPlayer> _livePreviewPlayers = <AudioPlayer>{};

  static Future<void> haltAllPreview() async {
    for (final player in _livePreviewPlayers.toList(growable: false)) {
      try {
        await player.stop();
      } catch (_) {}
    }
  }

  static const _prefsPrefix = 'room_audio_queue_v1_';
  static const _urlCachePrefsPrefix = 'room_audio_url_cache_v2_';

  final String roomId;
  RoomSharedAudioSyncController _sync;

  final ValueNotifier<List<DeviceAudioEntry>> library = ValueNotifier(const []);
  final ValueNotifier<List<DeviceAudioEntry>> queue = ValueNotifier(const []);
  final ValueNotifier<int> currentIndex = ValueNotifier(-1);
  final ValueNotifier<String?> previewingPath = ValueNotifier(null);
  final ValueNotifier<bool> previewPlaying = ValueNotifier(false);
  final ValueNotifier<bool> libraryLoading = ValueNotifier(false);
  final ValueNotifier<String?> libraryError = ValueNotifier(null);
  final ValueNotifier<bool> uploading = ValueNotifier(false);
  final ValueNotifier<String?> uploadingName = ValueNotifier(null);
  final ValueNotifier<String?> uploadingPath = ValueNotifier(null);
  final ValueNotifier<String?> activityLabel = ValueNotifier(null);
  /// When true, finishing a track replays the same index instead of advancing.
  final ValueNotifier<bool> loopOne = ValueNotifier(false);

  final AudioPlayer _previewPlayer = AudioPlayer();
  StreamSubscription<void>? _previewCompleteSub;

  final Map<String, String> _urlCache = {};
  final Map<String, Future<String?>> _inflightUploads = {};
  bool _urlCacheLoaded = false;

  bool _advancing = false;
  Future<void>? _readyFuture;

  RoomSharedAudioSyncController get sync => _sync;

  void bindSync(RoomSharedAudioSyncController sync) {
    if (!identical(_sync, sync)) {
      _sync.onNaturalComplete = null;
      _sync.isQueueAdvancing = null;
      _sync = sync;
    }
    _sync.onNaturalComplete = _handleNaturalComplete;
    _sync.isQueueAdvancing = () => _advancing;
  }

  Future<void> ensureReady() {
    return _readyFuture ??= _loadInitial();
  }

  Future<void> _loadInitial() async {
    // Join must not scan the phone or pop a permission dialog. The music
    // sheet calls [loadLibrary] when the DJ actually opens it.
    await Future.wait([loadPersistedQueue(), _loadUrlCache()]);
  }

  Future<void> loadLibrary() async {
    if (libraryLoading.value) return;
    libraryLoading.value = true;
    libraryError.value = null;
    try {
      // Device scan + permission dialog must not leave the sheet spinning.
      final files = await DeviceAudioLibrary.loadAudioFiles().timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          debugPrint('[RoomAudioQueue] device scan timed out');
          return const <DeviceAudioEntry>[];
        },
      );
      // Device-only list. Do NOT merge the queue in — that made remove-from-
      // queue reappear as a new "On this device" row for picker imports.
      library.value = files;
      if (files.isEmpty) {
        libraryError.value = 'No audio found or permission denied';
      }
    } catch (e) {
      debugPrint('[RoomAudioQueue] loadLibrary failed: $e');
      libraryError.value = 'Could not load audio files';
      library.value = const [];
    } finally {
      libraryLoading.value = false;
    }
  }

  Future<void> loadPersistedQueue() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsPrefix$userId');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final parsed = <DeviceAudioEntry>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final entry = DeviceAudioEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.path.isNotEmpty) parsed.add(entry);
      }
      queue.value = await DeviceAudioLibrary.existingOnly(parsed);
    } catch (e) {
      debugPrint('[RoomAudioQueue] load persisted failed: $e');
    }
  }

  Future<void> _persistQueue() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefsPrefix$userId',
        jsonEncode(queue.value.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[RoomAudioQueue] persist failed: $e');
    }
  }

  Future<void> importFiles(List<DeviceAudioEntry> files) async {
    if (files.isEmpty) return;
    final existing = await DeviceAudioLibrary.existingOnly(files);
    if (existing.isEmpty) return;
    final nextQueue = List<DeviceAudioEntry>.from(queue.value);
    for (final file in existing) {
      if (!nextQueue.contains(file)) nextQueue.add(file);
    }
    queue.value = nextQueue;
    await _persistQueue();
    // Warm CDN cache in the background so play starts faster for others.
    for (final file in existing) {
      unawaited(_ensureUploaded(file));
    }
  }

  Future<void> addToQueue(DeviceAudioEntry file) async {
    if (queue.value.contains(file)) return;
    queue.value = [...queue.value, file];
    await _persistQueue();
    unawaited(_ensureUploaded(file));
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    final next = List<DeviceAudioEntry>.from(queue.value)..removeAt(index);
    currentIndex.value = RoomSharedAudioQueueLogic.remapIndexAfterRemove(
      removedIndex: index,
      currentIndex: currentIndex.value,
    );
    queue.value = next;
    await _persistQueue();
  }

  bool isUploading(DeviceAudioEntry file) {
    if (!uploading.value) return false;
    final path = uploadingPath.value;
    if (path != null && path.isNotEmpty) return path == file.path;
    return uploadingName.value == file.name;
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final result = RoomSharedAudioQueueLogic.reorder(
      items: queue.value,
      oldIndex: oldIndex,
      newIndex: newIndex,
      currentIndex: currentIndex.value,
    );
    queue.value = result.items;
    currentIndex.value = result.currentIndex;
    await _persistQueue();
  }

  Future<void> togglePreview(DeviceAudioEntry file) async {
    if (previewingPath.value == file.path && previewPlaying.value) {
      await stopPreview();
      return;
    }
    try {
      await _previewPlayer.stop();
      await _previewPlayer.setReleaseMode(ReleaseMode.stop);
      await _previewPlayer.setSource(DeviceFileSource(file.path));
      await _previewPlayer.resume();
      previewingPath.value = file.path;
      previewPlaying.value = true;
    } catch (e) {
      debugPrint('[RoomAudioQueue] preview failed: $e');
      previewingPath.value = null;
      previewPlaying.value = false;
      activityLabel.value = 'Could not preview ${file.name}';
    }
  }

  void cancelAutoAdvance() {}

  Future<void> stopPreview() async {
    try {
      await _previewPlayer.stop();
    } catch (_) {}
    previewingPath.value = null;
    previewPlaying.value = false;
  }

  /// Play a dashboard library track. The mixer streams the URL into the mic.
  Future<String?> playLibraryTrack({
    required String url,
    required String title,
    int durationMs = 0,
  }) async {
    final sessionActive = _sync.session.value?.isActive == true;
    if (sessionActive && !_sync.canAdd && !_sync.isUploader) {
      return 'Room audio is already playing. Ask the person who started it to stop first.';
    }
    if (!url.startsWith('http')) return 'This song has no playable link';

    await stopPreview();
    currentIndex.value = -1;
    await RoomBgmMixer.instance.setLoop(loopOne.value);
    final durationSec = durationMs > 0 ? durationMs / 1000.0 : 0.0;
    try {
      activityLabel.value = 'Playing $title…';
      final cached = await LiveMusicFileCache.cachedPath(url);
      if (cached != null) {
        await _sync.playLocalFile(
          localPath: cached,
          title: title,
          duration: durationSec,
        );
        unawaited(
          _sync.publishRemoteUrl(
            audioUrl: url,
            title: title,
            duration: durationSec,
          ),
        );
      } else {
        await _sync.playAudio(
          audioUrl: url,
          title: title,
          duration: durationSec,
        );
        unawaited(LiveMusicFileCache.prefetch(url));
      }
      activityLabel.value = null;
      return null;
    } catch (e) {
      activityLabel.value = null;
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<String?> playForRoom(DeviceAudioEntry file) async {
    final qi = queue.value.indexWhere((e) => e.path == file.path);
    if (qi >= 0) currentIndex.value = qi;
    return _playFile(file, allowReplaceOwnTrack: _sync.isUploader);
  }

  Future<String?> playQueueAt(int index) async {
    if (index < 0 || index >= queue.value.length) {
      return 'Nothing in the queue to play';
    }
    currentIndex.value = index;
    return _playFile(queue.value[index], allowReplaceOwnTrack: true);
  }

  Future<String?> _playFile(
    DeviceAudioEntry file, {
    required bool allowReplaceOwnTrack,
  }) async {
    final sessionActive = _sync.session.value?.isActive == true;
    if (sessionActive && !_sync.canAdd) {
      final canReplace = allowReplaceOwnTrack && _sync.isUploader;
      if (!canReplace) {
        return 'Room audio is already playing. Ask the person who started it to stop first.';
      }
    }

    await stopPreview();

    final durationSec = (file.durationMs ?? 0) / 1000.0;
    final cachedUrl = await _lookupCachedUrl(file);

    try {
      // Mix into the published mic immediately. Viewers hear LiveKit, so
      // upload is only a compatibility cache for older clients.
      activityLabel.value = 'Playing ${file.name}…';
      await _sync.playLocalFile(
        localPath: file.path,
        title: file.name,
        duration: durationSec,
      );

      if (cachedUrl != null) {
        unawaited(
          _sync.publishRemoteUrl(
            audioUrl: cachedUrl,
            title: file.name,
            duration: durationSec,
          ),
        );
        activityLabel.value = null;
        return null;
      }

      unawaited(_shareUploadedUrl(file, durationSec));
      activityLabel.value = null;
      return null;
    } catch (e) {
      activityLabel.value = null;
      final raw = e.toString().replaceFirst('Exception: ', '').replaceFirst('Bad state: ', '');
      return raw;
    }
  }

  Future<void> _shareUploadedUrl(DeviceAudioEntry file, double durationSec) async {
    uploading.value = true;
    uploadingName.value = file.name;
    uploadingPath.value = file.path;
    try {
      final url = await _ensureUploaded(file);
      if (url == null) return;
      if (_sync.session.value?.isActive != true) return;
      await _sync.publishRemoteUrl(
        audioUrl: url,
        title: file.name,
        duration: durationSec,
      );
    } catch (e) {
      debugPrint('[RoomAudioQueue] background share failed: $e');
    } finally {
      uploading.value = false;
      uploadingName.value = null;
      uploadingPath.value = null;
    }
  }

  Future<void> _ensureUrlCacheLoaded() async {
    if (_urlCacheLoaded) return;
    await _loadUrlCache();
  }

  Future<void> _loadUrlCache() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      _urlCacheLoaded = true;
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_urlCachePrefsPrefix$userId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            final k = key?.toString() ?? '';
            final v = value?.toString() ?? '';
            if (k.isNotEmpty && v.startsWith('http')) {
              _urlCache[k] = v;
            }
          });
        }
      }
    } catch (e) {
      debugPrint('[RoomAudioQueue] load url cache failed: $e');
    } finally {
      _urlCacheLoaded = true;
    }
  }

  Future<void> _persistUrlCache() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_urlCachePrefsPrefix$userId',
        jsonEncode(_urlCache),
      );
    } catch (e) {
      debugPrint('[RoomAudioQueue] persist url cache failed: $e');
    }
  }

  Future<String?> _fileCacheKey(DeviceAudioEntry file) async {
    if (file.path.isEmpty) return null;
    try {
      final f = File(file.path);
      if (!await f.exists()) return null;
      final len = file.size ?? await f.length();
      return base64Url
          .encode(utf8.encode('${file.path}|$len'))
          .replaceAll('=', '');
    } catch (_) {
      return base64Url.encode(utf8.encode(file.path)).replaceAll('=', '');
    }
  }

  Future<String?> _lookupCachedUrl(DeviceAudioEntry file) async {
    await _ensureUrlCacheLoaded();
    final byPath = _urlCache['path:${file.path}'];
    if (byPath != null && byPath.startsWith('http')) return byPath;

    final key = await _fileCacheKey(file);
    if (key == null) return null;
    final byKey = _urlCache[key];
    if (byKey != null && byKey.startsWith('http')) {
      _urlCache['path:${file.path}'] = byKey;
      unawaited(_persistUrlCache());
      return byKey;
    }
    return null;
  }

  Future<String?> _ensureUploaded(DeviceAudioEntry file) async {
    final existing = await _lookupCachedUrl(file);
    if (existing != null) return existing;

    final key = await _fileCacheKey(file);
    if (key == null) return null;

    return _inflightUploads.putIfAbsent(key, () async {
      try {
        final url = await _uploadAudio(File(file.path), file.name, key);
        if (url != null) {
          _urlCache[key] = url;
          _urlCache['path:${file.path}'] = url;
          unawaited(_persistUrlCache());
        }
        return url;
      } finally {
        _inflightUploads.remove(key);
      }
    });
  }

  Future<String?> _uploadAudio(
    File file,
    String fileName,
    String cacheKey,
  ) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return null;

    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : 'mp3';
    final objectPath = '$userId/room_audio/by_file/$cacheKey.$ext';
    final contentType = switch (ext) {
      'mp3' || 'mpeg' => 'audio/mpeg',
      'm4a' || 'aac' => 'audio/mp4',
      'wav' => 'audio/wav',
      'ogg' => 'audio/ogg',
      'flac' => 'audio/flac',
      _ => 'audio/mpeg',
    };

    final storage = Supabase.instance.client.storage.from('chat_assets');
    final publicUrl = storage.getPublicUrl(objectPath);

    try {
      await storage.upload(
        objectPath,
        file,
        fileOptions: FileOptions(
          upsert: true,
          contentType: contentType,
          cacheControl: 'public, max-age=31536000, immutable',
        ),
      );
    } catch (e) {
      debugPrint('[RoomAudioQueue] upload note: $e');
      if (publicUrl.isEmpty) rethrow;
      // Object may already exist from a prior success — still require Spaces.
    }

    await UploadService.instance.mirrorPublicObjectToSpaces(
      bucket: 'chat_assets',
      objectPath: objectPath,
      bytes: await file.readAsBytes(),
      contentType: contentType,
      filename: '$cacheKey.$ext',
    );

    return publicUrl;
  }

  void _handleNaturalComplete() {
    unawaited(_advanceAfterComplete());
  }

  int _resolveCurrentQueueIndex() {
    final idx = currentIndex.value;
    if (idx >= 0 && idx < queue.value.length) return idx;

    final session = _sync.session.value;
    if (session == null || !session.isActive) return idx;

    final byTitle = queue.value.indexWhere((e) => e.name == session.title);
    if (byTitle >= 0) return byTitle;

    for (var i = 0; i < queue.value.length; i++) {
      final byPath = _urlCache['path:${queue.value[i].path}'];
      if (byPath != null && byPath == session.audioUrl) return i;
    }
    return idx;
  }

  Future<void> _advanceAfterComplete() async {
    if (_advancing) return;
    if (!_sync.isUploader) return;
    _advancing = true;
    try {
      await _sync.runWithoutNaturalComplete(() async {
        if (uploading.value) return;
        if (_sync.session.value?.isActive != true) return;

        final session = _sync.session.value;
        final queuedTitle = currentIndex.value >= 0 &&
                currentIndex.value < queue.value.length
            ? queue.value[currentIndex.value].name
            : null;
        final playingQueueTrack =
            session != null && queuedTitle != null && queuedTitle == session.title;
        if (!playingQueueTrack) {
          final url = session?.audioUrl ?? '';
          if (loopOne.value && url.startsWith('http') && session != null) {
            activityLabel.value = 'Repeating: ${session.title}';
            final error = await playLibraryTrack(
              url: url,
              title: session.title,
              durationMs: (session.duration * 1000).round(),
            );
            if (error == null) return;
          }
          if (_sync.isUploader && _sync.session.value?.isActive == true) {
            await _sync.stopAudio(reason: 'library_complete');
          }
          activityLabel.value = null;
          return;
        }

        final length = queue.value.length;
        if (length <= 0) {
          if (_sync.isUploader && _sync.session.value?.isActive == true) {
            await _sync.stopAudio(reason: 'queue_empty');
          }
          activityLabel.value = null;
          return;
        }

        final resolved = _resolveCurrentQueueIndex();
        if (resolved >= 0 && resolved != currentIndex.value) {
          currentIndex.value = resolved;
        } else if (resolved < 0) {
          currentIndex.value = 0;
        }

        if (loopOne.value && currentIndex.value >= 0) {
          final name = queue.value[currentIndex.value].name;
          activityLabel.value = 'Repeating: $name';
          final error = await _playFile(
            queue.value[currentIndex.value],
            allowReplaceOwnTrack: true,
          );
          if (error == null) return;
        }

        var next = RoomSharedAudioQueueLogic.nextIndex(
          currentIndex: currentIndex.value,
          length: length,
        );
        var skipped = 0;
        while (next >= 0 && skipped < length) {
          currentIndex.value = next;
          final name = queue.value[next].name;
          activityLabel.value = next == 0
              ? 'Queue restarting: $name'
              : 'Playing next: $name';
          final error = await _playFile(
            queue.value[next],
            allowReplaceOwnTrack: true,
          );
          if (error == null) return;
          debugPrint('[RoomAudioQueue] skip $name: $error');
          activityLabel.value = 'Skipped $name';
          skipped += 1;
          next = RoomSharedAudioQueueLogic.nextIndex(
            currentIndex: next,
            length: length,
          );
        }

        if (length > 0) {
          currentIndex.value = 0;
          activityLabel.value = 'Queue restarting: ${queue.value[0].name}';
          final error = await _playFile(
            queue.value[0],
            allowReplaceOwnTrack: true,
          );
          if (error == null) return;
        }

        if (_sync.isUploader && _sync.session.value?.isActive == true) {
          await _sync.stopAudio(reason: 'queue_all_failed');
        }
        activityLabel.value = null;
      });
    } finally {
      _advancing = false;
    }
  }

  Future<void> skipToNext() async {
    if (!_sync.canControl) return;
    final length = queue.value.length;
    if (length <= 0) return;
    final next = RoomSharedAudioQueueLogic.nextIndex(
      currentIndex: currentIndex.value,
      length: length,
    );
    if (next < 0) return;
    await playQueueAt(next);
  }

  Future<void> skipToPrevious() async {
    if (!_sync.canControl) return;
    final length = queue.value.length;
    if (length <= 0) return;
    // Restart current track if already past the first few seconds.
    final pos = _sync.playbackPosition.value;
    if (pos > 3 && currentIndex.value >= 0) {
      await _sync.seekTo(0);
      return;
    }
    final prev = RoomSharedAudioQueueLogic.previousIndex(
      currentIndex: currentIndex.value,
      length: length,
    );
    if (prev < 0) return;
    await playQueueAt(prev);
  }

  void toggleLoopOne() {
    loopOne.value = !loopOne.value;
    unawaited(RoomBgmMixer.instance.setLoop(loopOne.value));
  }

  Future<void> dispose() async {
    _sync.onNaturalComplete = null;
    _sync.isQueueAdvancing = null;
    await stopPreview();
    await _previewCompleteSub?.cancel();
    _livePreviewPlayers.remove(_previewPlayer);
    try {
      await _previewPlayer.stop();
    } catch (_) {}
    try {
      await _previewPlayer.release();
    } catch (_) {}
    await _previewPlayer.dispose();
    library.dispose();
    queue.dispose();
    currentIndex.dispose();
    previewingPath.dispose();
    previewPlaying.dispose();
    libraryLoading.dispose();
    libraryError.dispose();
    uploading.dispose();
    uploadingName.dispose();
    activityLabel.dispose();
    loopOne.dispose();
  }
}
