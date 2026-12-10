import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';

enum PhotoSource { camera, gallery }

class PhotoTooLargeException implements Exception {
  const PhotoTooLargeException();
}

/// A chosen photo held in memory. Works the same on Android, iOS and web
/// (a browser has no file paths, so we never rely on `dart:io File`).
class PickedPhoto {
  const PickedPhoto({required this.bytes, required this.name});

  final Uint8List bytes;
  final String name;

  MultipartFile toMultipart() => MultipartFile.fromBytes(bytes, filename: name);
}

/// Picks a photo and shrinks it so it stays under the backend's 1 MB limit.
/// Wrapped in a class so tests can replace it.
class PhotoPicker {
  PhotoPicker([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  static const maxBytes = 1024 * 1024;

  /// Returns the photo, or null if the user cancelled.
  Future<PickedPhoto?> pick(PhotoSource source) async {
    final file = await _picker.pickImage(
      source: source == PhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 75,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > maxBytes) throw const PhotoTooLargeException();
    return PickedPhoto(bytes: bytes, name: _jpgOrPngName(file.name));
  }

  /// The backend accepts .jpg/.jpeg/.png. Browsers sometimes give names
  /// without an extension (e.g. "image"), so make sure one is there.
  static String _jpgOrPngName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png')) {
      return name;
    }
    return '${name.isEmpty ? 'photo' : name}.jpg';
  }
}
