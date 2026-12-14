import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AndroidStatusBarHelper {
  /// Normal app screens (Home / Me / Privacy) ke liye visible status bar
  static Future<void> showNormalStatusBar({bool isDarkBackground = true}) async {
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            isDarkBackground ? Brightness.light : Brightness.dark,
        statusBarBrightness:
            isDarkBackground ? Brightness.dark : Brightness.light,
        systemNavigationBarColor:
            isDarkBackground ? const Color(0xFF0E0E12) : Colors.white,
        systemNavigationBarIconBrightness:
            isDarkBackground ? Brightness.light : Brightness.dark,
      ),
    );
  }

  /// Fullscreen video playback ke dauran immersive mode
  static Future<void> enterVideoFullscreen() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );
  }
}
