import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PrivacyVaultHelper {
  /// App ke private folder ka path banata hai (media scan se bahar)
  static Future<Directory> getPrivateDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final privateDir = Directory(p.join(supportDir.path, '.privacy_vault'));
    if (!await privateDir.exists()) {
      await privateDir.create(recursive: true);
    }
    return privateDir;
  }

  /// `+` button tap karne par videos ya audio/music pick karke private folder mein hide karta hai
  static Future<File?> pickAndHideMedia(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowMultiple: false,
        allowedExtensions: [
          'mp4', 'mkv', 'avi', 'mov', 'flv', 'wmv', '3gp', 'webm',
          'mp3', 'aac', 'm4a', 'wav', 'ogg', 'flac',
        ],
      );

      if (result == null || result.files.single.path == null) {
        return null;
      }

      final sourceFile = File(result.files.single.path!);
      if (!await sourceFile.exists()) {
        return null;
      }

      final privateDir = await getPrivateDirectory();
      final safeName =
          '${DateTime.now().millisecondsSinceEpoch}_${p.basename(sourceFile.path)}';
      final destFile = File(p.join(privateDir.path, safeName));

      // Pehle private folder mein copy karein taaki data loss na ho
      await sourceFile.copy(destFile.path);

      // Original file delete karne ki koshish (agar scoped storage/path allow kare)
      try {
        if (await sourceFile.exists()) {
          await sourceFile.delete();
        }
      } catch (_) {
        // Agar direct delete blocked ho toh copy private vault mein safe rahegi
      }

      return destFile;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add private file: $e')),
        );
      }
      return null;
    }
  }
}
