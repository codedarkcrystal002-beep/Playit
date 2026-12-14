import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class FastScreenshotHelper {
  static bool _isCapturing = false;

  /// Lag-free screenshot capture jo UI thread ko block nahi karta
  static Future<String?> captureWithoutLag(
    BuildContext context,
    GlobalKey boundaryKey, {
    double pixelRatio = 1.0, // High DPI se lag kam karne ke liye 1.0 - 1.5 rakhein
  }) async {
    if (_isCapturing) return null;
    _isCapturing = true;

    try {
      final renderObject = boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        return null;
      }

      // Agar boundary abhi paint ho rahi ho toh next frame ka wait karein
      if (renderObject.debugNeedsPaint) {
        await WidgetsBinding.instance.endOfFrame;
      }

      final ui.Image image = await renderObject.toImage(pixelRatio: pixelRatio);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose(); // Memory jaldi free karne ke liye

      if (byteData == null) return null;
      final Uint8List pngBytes = byteData.buffer.asUint8List();

      final baseDir = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final captureDir = Directory(p.join(baseDir.path, 'Frame Capture Folder'));
      if (!await captureDir.exists()) {
        await captureDir.create(recursive: true);
      }

      final fileName = 'shot_${DateTime.now().millisecondsSinceEpoch}.png';
      final filePath = p.join(captureDir.path, fileName);

      // File write ko async run karein
      final File outFile = File(filePath);
      await outFile.writeAsBytes(pngBytes, flush: false);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to $filePath'),
            duration: const Duration(seconds: 1),
          ),
        );
      }
      return filePath;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Screenshot failed: $e')),
        );
      }
      return null;
    } finally {
      _isCapturing = false;
    }
  }
}
