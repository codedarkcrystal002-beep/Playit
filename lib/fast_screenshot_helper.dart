import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart'; // File save karne ke liye (Optional)
import 'dart:io';

class ScreenshotScreen extends StatefulWidget {
  @override
  _ScreenshotScreenState createState() => _ScreenshotScreenState();
}

class _ScreenshotScreenState extends State<ScreenshotScreen> {
  // 1. GlobalKey banayein RepaintBoundary ke liye
  final GlobalKey _globalKey = GlobalKey();
  bool _isCapturing = false;

  // 2. Screenshot capture karne ka function
  Future<void> _captureScreenshot() async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);

    try {
      // RepaintBoundary ko dhoondein
      final RenderRepaintBoundary boundary =
          _globalKey.currentContext!.findRenderObject() as RenderRepaintBoundary;

      // Image capture karein (pixelRatio 1.0 rakhna fast hota hai)
      final ui.Image image = await boundary.toImage(pixelRatio: 1.0);
      
      // Raw bytes nikalein (ye process fast hota hai)
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);

      if (byteData != null) {
        final Uint8List rawBytes = byteData.buffer.asUint8List();
        final int width = image.width;
        final int height = image.height;

        // 3. Heavy PNG encoding kaam background Isolate mein bhejein
        final Uint8List pngBytes = await compute(_encodeToPng, {
          'width': width,
          'height': height,
          'rawBytes': rawBytes,
        });

        // 4. File ko save karein (Yahan aap apna save logic dal sakte hain)
        await _saveImageFile(pngBytes);
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Screenshot saved successfully!')),
        );
      }
    } catch (e) {
      print("Screenshot Error: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to take screenshot')),
      );
    } finally {
      setState(() => _isCapturing = false);
    }
  }

  // File save karne ka logic
  Future<void> _saveImageFile(Uint8List bytes) async {
    final directory = await getApplicationDocumentsDirectory();
    final imagePath = File('${directory.path}/screenshot_${DateTime.now().millisecondsSinceEpoch}.png');
    await imagePath.writeAsBytes(bytes);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('No Lag Screenshot')),
      body: Column(
        children: [
          Expanded(
            child: Center(
              // 5. YAHAN REPAINT BOUNDARY LAGAYEIN
              // Jis widget ka screenshot chahiye, use iske andar rakhein
              child: RepaintBoundary(
                key: _globalKey,
                child: Container(
                  width: 300,
                  height: 300,
                  color: Colors.blue,
                  child: Center(
                    child: Text(
                      'Capture Me!',
                      style: TextStyle(color: Colors.white, fontSize: 24),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20.0),
            child: ElevatedButton.icon(
              onPressed: _isCapturing ? null : _captureScreenshot,
              icon: _isCapturing 
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) 
                  : Icon(Icons.camera_alt),
              label: Text(_isCapturing ? 'Capturing...' : 'Take Screenshot'),
            ),
          ),
        ],
      ),
    );
  }
}

// 6. TOP-LEVEL FUNCTION (Isolate ke liye zaroori hai, class ke bahar hona chahiye)
Uint8List _encodeToPng(Map<String, dynamic> data) {
  final int width = data['width'];
  final int height = data['height'];
  final Uint8List rawBytes = data['rawBytes'];

  // Raw RGBA bytes ko image object mein convert karein
  img.Image image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rawBytes.buffer,
    numChannels: 4, // RGBA
  );

  // PNG format mein encode karein (Ye lag ka main reason hota hai, jo ab background mein ho raha hai)
  return Uint8List.fromList(img.encodePng(image));
}
