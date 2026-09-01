/// ISIS MARKET — Product image upload to Supabase Storage.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ImageUploadService {
  static const productBucket = 'product-images';
  static const restaurantBucket = 'restaurant-assets';

  /// Opens a file picker and returns local bytes + extension, or null if cancelled.
  Future<({Uint8List bytes, String extension})?> pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null && file.path != null) {
      return (
        bytes: await File(file.path!).readAsBytes(),
        extension: _extFromName(file.name),
      );
    }
    if (bytes == null) return null;
    return (bytes: bytes, extension: _extFromName(file.name));
  }

  String _extFromName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot == -1) return 'jpg';
    return name.substring(dot + 1).toLowerCase();
  }

  Future<String?> uploadProductImage({
    required String restaurantId,
    required String productId,
    required Uint8List bytes,
    required String extension,
  }) async {
    final safeExt = extension.replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _uploadImage(
      bucket: productBucket,
      bytes: bytes,
      path:
          '$restaurantId/$productId/${DateTime.now().millisecondsSinceEpoch}.$safeExt',
    );
  }

  Future<String?> uploadRestaurantLogo({
    required String restaurantId,
    required Uint8List bytes,
    required String extension,
  }) async {
    final safeExt = extension.replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _uploadImage(
      bucket: restaurantBucket,
      bytes: bytes,
      path: '$restaurantId/logo.$safeExt',
    );
  }

  Future<String?> uploadRestaurantCover({
    required String restaurantId,
    required Uint8List bytes,
    required String extension,
  }) async {
    final safeExt = extension.replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _uploadImage(
      bucket: restaurantBucket,
      bytes: bytes,
      path: '$restaurantId/cover.$safeExt',
    );
  }

  Future<String?> _uploadImage({
    required String bucket,
    required Uint8List bytes,
    required String path,
  }) async {
    if (!AppConfig.isSupabaseConfigured) {
      AppLogger.instance.warning(
        'Supabase not configured — image saved locally only',
        tag: 'ImageUpload',
      );
      return null;
    }

    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      throw Exception('Sign in online to upload images.');
    }

    await client.storage.from(bucket).uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );

    return client.storage.from(bucket).getPublicUrl(path);
  }
}

final imageUploadServiceProvider = Provider<ImageUploadService>((ref) {
  return ImageUploadService();
});
