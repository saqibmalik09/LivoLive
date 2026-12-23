import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart' as dio;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:sk_live/core/theme/app_colors.dart';
import 'package:sk_live/core/util/app_constants.dart';
import 'package:sk_live/core/util/dev_log.dart';

enum UploadCropAspect { square, landscape16x9, portrait9x16 }

class UploadService {
  UploadService._();
  static final instance = UploadService._();

  final _picker = ImagePicker();
  final _supabase = Supabase.instance.client;

  Future<String?> pickAndUploadAgencyLogo(BuildContext context) {
    return _pickCropAndUpload(
      context: context,
      cropAspect: UploadCropAspect.square,
      bucket: 'profiles',
      pathPrefix: 'agency_logos/',
      updateUser: false,
      cropTitle: 'Crop agency logo',
    );
  }

  Future<String?> pickAndUploadImage({
    required bool isAvatar,
    required BuildContext context,
  }) async {
    final kind = await _showImageOrGifPicker(
      context,
      title: isAvatar ? 'Profile photo' : 'Banner',
    );
    if (kind == null) return null;
    if (kind == _ImageUploadKind.gif) {
      return _pickAndUploadGif(
        context: context,
        bucket: 'profiles',
        pathPrefix: '',
        updateUser: true,
        profileIsAvatar: isAvatar,
      );
    }
    return _pickCropAndUpload(
      context: context,
      cropAspect: isAvatar
          ? UploadCropAspect.square
          : UploadCropAspect.landscape16x9,
      bucket: 'profiles',
      updateUser: true,
      profileIsAvatar: isAvatar,
      // Home cards paint this at ~50px. Keep the stored file small so the
      // first CDN fetch is a thumbnail-sized JPEG, not a camera original.
      maxWidth: isAvatar ? 512 : 1280,
      maxHeight: isAvatar ? 512 : 720,
      compressQuality: isAvatar ? 82 : 80,
      pickMaxDimension: isAvatar ? 1280 : 1600,
      pickQuality: isAvatar ? 82 : 82,
    );
  }

  Future<String?> pickAndUploadCoverPhoto(BuildContext context) async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw 'User not authenticated';

      final row = await _supabase
          .from('users')
          .select('cover_images')
          .eq('id', user.id)
          .maybeSingle();
      final existing = _parseCoverImages(row?['cover_images']);
      if (existing.length >= 3) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Maximum 3 cover photos allowed'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return null;
      }

      final publicUrl = await _pickCropAndUpload(
        context: context,
        cropAspect: UploadCropAspect.square,
        bucket: 'profiles',
        pathPrefix: 'covers/',
        updateUser: false,
        cropTitle: 'Crop cover photo',
      );
      if (publicUrl == null) return null;

      final updated = [...existing, publicUrl];
      await _supabase
          .from('users')
          .update({'cover_images': updated})
          .eq('id', user.id);

      return publicUrl;
    } catch (e) {
      debugPrint('COVER_UPLOAD_ERROR: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  Future<void> removeCoverPhoto(String url) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final row = await _supabase
        .from('users')
        .select('cover_images')
        .eq('id', user.id)
        .maybeSingle();
    final existing = _parseCoverImages(row?['cover_images']);
    final updated = existing.where((u) => u != url).toList();
    await _supabase
        .from('users')
        .update({'cover_images': updated})
        .eq('id', user.id);
  }

  List<String> _parseCoverImages(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }

  Future<String?> pickRoomCover(BuildContext context) async {
    final kind = await _showImageOrGifPicker(
      context,
      title: 'Room listing cover',
    );
    if (kind == null) return null;
    if (kind == _ImageUploadKind.gif) {
      return _pickAndUploadGif(
        context: context,
        bucket: 'profiles',
        pathPrefix: 'rooms/',
        updateUser: false,
      );
    }
    return _pickCropAndUpload(
      context: context,
      cropAspect: UploadCropAspect.square,
      bucket: 'profiles',
      pathPrefix: 'rooms/',
      updateUser: false,
      // Listing cover: square JPEG, capped so room cards stay light.
      maxWidth: 1080,
      maxHeight: 1080,
      compressQuality: 78,
      pickMaxDimension: 1600,
      pickQuality: 82,
    );
  }

  /// GIF keep animation — no crop / JPEG re-encode.
  Future<String?> _pickAndUploadGif({
    required BuildContext context,
    required String bucket,
    String pathPrefix = '',
    required bool updateUser,
    bool profileIsAvatar = true,
  }) async {
    try {
      // Android often returns a content URI with a null path. Bytes keep the
      // original GIF; ImagePicker would flatten it to JPEG.
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['gif'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return null;

      final picked = result.files.single;
      final path = picked.path;
      Uint8List? bytes = picked.bytes;
      if ((bytes == null || bytes.isEmpty) && path != null && path.isNotEmpty) {
        bytes = await File(path).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return null;

      final user = _supabase.auth.currentUser;
      if (user == null) throw 'User not authenticated';

      // Keep listing / avatar GIFs bounded (animation + bandwidth).
      if (bytes.length > 8 * 1024 * 1024) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('GIF must be under 8 MB'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return null;
      }
      if (!_isGifBytes(bytes)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please pick an animated GIF'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return null;
      }

      final fileName = '${DateTime.now().millisecondsSinceEpoch}.gif';
      final filePath = '${user.id}/$pathPrefix$fileName';

      await _supabase.storage
          .from(bucket)
          .uploadBinary(
            filePath,
            bytes,
            fileOptions: const FileOptions(
              cacheControl: '3600',
              upsert: true,
              contentType: 'image/gif',
            ),
          );
      await _mirrorPublicObjectToSpaces(
        bucket: bucket,
        objectPath: filePath,
        bytes: bytes,
        contentType: 'image/gif',
        filename: fileName,
      );

      final publicUrl = _supabase.storage.from(bucket).getPublicUrl(filePath);
      if (updateUser) {
        final updateData = profileIsAvatar
            ? {'avatar_url': publicUrl}
            : {'banner_url': publicUrl};
        await _supabase.from('users').update(updateData).eq('id', user.id);
      }
      return publicUrl;
    } catch (e) {
      debugPrint('UPLOAD_GIF_ERROR: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('GIF upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  static bool _isGifBytes(Uint8List bytes) {
    if (bytes.length < 6) return false;
    return bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61;
  }

  Future<String?> pickRoomBackground(BuildContext context) async {
    final type = await _showRoomBackgroundTypePicker(context);
    if (type == null) return null;
    if (type == _RoomBackgroundUploadType.svga) {
      return _pickAndUploadSvga(context);
    }
    return _pickCropAndUpload(
      context: context,
      cropAspect: UploadCropAspect.portrait9x16,
      bucket: 'room_backgrounds',
      pathPrefix: '',
      updateUser: false,
      cropTitle: 'Crop room background (9:16)',
      // Live bg / effect custom image: phone-sized JPEG, not raw camera PNG.
      maxWidth: 1080,
      maxHeight: 1920,
      compressQuality: 75,
      pickMaxDimension: 2048,
      pickQuality: 80,
    );
  }

  Future<String?> _pickAndUploadSvga(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['svga'],
        withData: false,
      );
      if (result == null || result.files.isEmpty) return null;

      final picked = result.files.single;
      final path = picked.path;
      if (path == null || path.isEmpty) return null;

      final user = _supabase.auth.currentUser;
      if (user == null) throw 'User not authenticated';

      final file = File(path);
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.svga';
      final filePath = '${user.id}/$fileName';

      await _supabase.storage
          .from('room_backgrounds')
          .upload(
            filePath,
            file,
            fileOptions: const FileOptions(
              cacheControl: '3600',
              upsert: true,
              contentType: 'application/octet-stream',
            ),
          );
      await _mirrorPublicObjectToSpaces(
        bucket: 'room_backgrounds',
        objectPath: filePath,
        bytes: await file.readAsBytes(),
        contentType: 'application/octet-stream',
        filename: fileName,
      );

      return _supabase.storage.from('room_backgrounds').getPublicUrl(filePath);
    } catch (e) {
      debugPrint('UPLOAD_SVGA_ERROR: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('SVGA upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  Future<String?> pickSupportScreenshot(BuildContext context) async {
    return _pickCropAndUpload(
      context: context,
      cropAspect: UploadCropAspect.landscape16x9,
      bucket: 'support_attachments',
      pathPrefix: 'support/',
      updateUser: false,
    );
  }

  Future<String?> _pickCropAndUpload({
    required BuildContext context,
    required UploadCropAspect cropAspect,
    required String bucket,
    String pathPrefix = '',
    required bool updateUser,
    bool profileIsAvatar = true,
    String cropTitle = 'Crop Image',
    int? maxWidth,
    int? maxHeight,
    int compressQuality = 85,
    ImageCompressFormat compressFormat = ImageCompressFormat.jpg,
    int pickMaxDimension = 2048,
    int pickQuality = 85,
  }) async {
    try {
      final source = await _showSourcePicker(context);
      if (source == null) return null;

      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: pickMaxDimension.toDouble(),
        maxHeight: pickMaxDimension.toDouble(),
        imageQuality: pickQuality,
      );

      if (pickedFile == null) return null;

      final CropAspectRatio aspectRatio;
      final CropAspectRatioPreset initPreset;
      switch (cropAspect) {
        case UploadCropAspect.square:
          aspectRatio = const CropAspectRatio(ratioX: 1, ratioY: 1);
          initPreset = CropAspectRatioPreset.square;
        case UploadCropAspect.landscape16x9:
          aspectRatio = const CropAspectRatio(ratioX: 16, ratioY: 9);
          initPreset = CropAspectRatioPreset.ratio16x9;
        case UploadCropAspect.portrait9x16:
          aspectRatio = const CropAspectRatio(ratioX: 9, ratioY: 16);
          initPreset = CropAspectRatioPreset.original;
      }

      final croppedFile = await ImageCropper().cropImage(
        sourcePath: pickedFile.path,
        aspectRatio: aspectRatio,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        compressFormat: compressFormat,
        compressQuality: compressQuality.clamp(1, 100),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: cropTitle,
            toolbarColor: AppColors.primary,
            statusBarColor: AppColors.primary,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: initPreset,
            lockAspectRatio: true,
            hideBottomControls: false,
          ),
          IOSUiSettings(
            title: cropTitle,
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
        ],
      );

      if (croppedFile == null) return null;

      final user = _supabase.auth.currentUser;
      if (user == null) throw 'User not authenticated';

      final file = File(croppedFile.path);
      final fileExt = compressFormat == ImageCompressFormat.png ? 'png' : 'jpg';
      final contentType = compressFormat == ImageCompressFormat.png
          ? 'image/png'
          : 'image/jpeg';
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.$fileExt';

      final filePath = '${user.id}/$pathPrefix$fileName';

      await _supabase.storage
          .from(bucket)
          .upload(
            filePath,
            file,
            fileOptions: FileOptions(
              cacheControl: '3600',
              upsert: true,
              contentType: contentType,
            ),
          );
      await _mirrorPublicObjectToSpaces(
        bucket: bucket,
        objectPath: filePath,
        bytes: await file.readAsBytes(),
        contentType: contentType,
        filename: fileName,
      );

      final String publicUrl = _supabase.storage
          .from(bucket)
          .getPublicUrl(filePath);
      devLog('--- [DEBUG] Uploaded to Storage, Public URL: $publicUrl');

      if (updateUser) {
        final updateData = profileIsAvatar
            ? {'avatar_url': publicUrl}
            : {'banner_url': publicUrl};
        await _supabase.from('users').update(updateData).eq('id', user.id);
      }

      return publicUrl;
    } catch (e) {
      debugPrint('UPLOAD_SERVICE_ERROR: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  /// Copy the same object onto Spaces so current-app CDN reads succeed.
  /// Storage remains the URL written to the database for old clients.
  /// Throws if Spaces did not accept the file.
  Future<void> mirrorPublicObjectToSpaces({
    required String bucket,
    required String objectPath,
    required List<int> bytes,
    required String contentType,
    required String filename,
  }) async {
    if (bytes.isEmpty) {
      throw 'Empty upload';
    }
    final token = _supabase.auth.currentSession?.accessToken;
    if (token == null || token.isEmpty) {
      throw 'User not authenticated';
    }
    final client = dio.Dio(
      dio.BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        sendTimeout: const Duration(seconds: 25),
        receiveTimeout: const Duration(seconds: 12),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    final response = await client.post<Map<String, dynamic>>(
      '${AppConstants.realtimeGatewayUrl}/v1/media/upload',
      data: dio.FormData.fromMap({
        'bucket': bucket,
        'path': objectPath,
        'contentType': contentType,
        'file': dio.MultipartFile.fromBytes(bytes, filename: filename),
      }),
    );
    final body = response.data;
    if (response.statusCode != 200 || body == null || body['ok'] != true) {
      throw body?['error'] ?? 'Spaces upload failed';
    }
  }

  Future<void> _mirrorPublicObjectToSpaces({
    required String bucket,
    required String objectPath,
    required List<int> bytes,
    required String contentType,
    required String filename,
  }) {
    return mirrorPublicObjectToSpaces(
      bucket: bucket,
      objectPath: objectPath,
      bytes: bytes,
      contentType: contentType,
      filename: filename,
    );
  }

  static String contentTypeForPath(String path) {
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'svga':
        return 'application/octet-stream';
      case 'mp3':
      case 'mpeg':
        return 'audio/mpeg';
      case 'm4a':
      case 'aac':
        return 'audio/mp4';
      case 'wav':
        return 'audio/wav';
      case 'ogg':
        return 'audio/ogg';
      case 'mp4':
        return 'video/mp4';
      default:
        return 'application/octet-stream';
    }
  }

  Future<_RoomBackgroundUploadType?> _showRoomBackgroundTypePicker(
    BuildContext context,
  ) async {
    return showModalBottomSheet<_RoomBackgroundUploadType>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Room Background',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Iconsax.gallery),
                title: const Text('Photo (9:16 crop)'),
                subtitle: const Text('JPEG, PNG, WebP'),
                onTap: () =>
                    Navigator.pop(context, _RoomBackgroundUploadType.image),
              ),
              ListTile(
                leading: const Icon(Iconsax.video_play),
                title: const Text('SVGA animation'),
                subtitle: const Text('.svga file from device'),
                onTap: () =>
                    Navigator.pop(context, _RoomBackgroundUploadType.svga),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Future<_ImageUploadKind?> _showImageOrGifPicker(
    BuildContext context, {
    required String title,
  }) async {
    return showModalBottomSheet<_ImageUploadKind>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Iconsax.gallery),
                title: const Text('Photo'),
                subtitle: const Text('Crop · JPEG / PNG'),
                onTap: () => Navigator.pop(context, _ImageUploadKind.photo),
              ),
              ListTile(
                leading: const Icon(Iconsax.video_play),
                title: const Text('Animated GIF'),
                subtitle: const Text('Keeps animation · max 8 MB'),
                onTap: () => Navigator.pop(context, _ImageUploadKind.gif),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Future<ImageSource?> _showSourcePicker(BuildContext context) async {
    return showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Select Image Source',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Iconsax.camera),
                title: const Text('Take Photo'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Iconsax.gallery),
                title: const Text('Upload from Gallery'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

enum _RoomBackgroundUploadType { image, svga }

enum _ImageUploadKind { photo, gif }
