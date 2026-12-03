import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:palette_generator/palette_generator.dart';
import 'players.dart';

class CoolEdgeOverlay extends StatefulWidget {
  final int mode;
  final List<Color> colors;
  final double thickness;
  final double transparency;
  final double speed;
  final Widget child;
  const CoolEdgeOverlay({super.key, required this.mode, required this.colors, required this.thickness, required this.transparency, required this.speed, required this.child});
  @override
  State<CoolEdgeOverlay> createState() => _CoolEdgeOverlayState();
}

class _CoolEdgeOverlayState extends State<CoolEdgeOverlay> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: Duration(milliseconds: (4000 / widget.speed.clamp(0.3, 3.0)).toInt()))..repeat();
  }

  @override
  void didUpdateWidget(covariant CoolEdgeOverlay old) {
    super.didUpdateWidget(old);
    if (old.speed != widget.speed) {
      _ctrl.duration = Duration(milliseconds: (4000 / widget.speed.clamp(0.3, 3.0)).toInt());
      if (widget.mode != 0) _ctrl.repeat();
    }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == 0) return widget.child;
    return Stack(
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) => CustomPaint(
              size: MediaQuery.of(context).size,
              painter: _CoolEdgePainter(progress: _ctrl.value, mode: widget.mode, colors: widget.colors, thickness: widget.thickness, transparency: widget.transparency),
            ),
          ),
        ),
      ],
    );
  }
}

class _CoolEdgePainter extends CustomPainter {
  final double progress;
  final int mode;
  final List<Color> colors;
  final double thickness;
  final double transparency;
  _CoolEdgePainter({required this.progress, required this.mode, required this.colors, required this.thickness, required this.transparency});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final shader = SweepGradient(
      colors: [...colors, colors.first],
      transform: GradientRotation(progress * 2 * pi),
    ).createShader(rect);

    if (mode == 1) {
      final paint = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      final path = Path();
      const waveFreq = 18;
      for (int i = 0; i <= 120; i++) {
        final t = i / 120;
        final w = sin(t * pi * waveFreq + progress * pi * 4).abs() * (thickness * 0.7);
        final x = t * size.width;
        if (i == 0) path.moveTo(x, w); else path.lineTo(x, w);
      }
      for (int i = 0; i <= 160; i++) {
        final t = i / 160;
        final w = sin(t * pi * (waveFreq + 6) + progress * pi * 4).abs() * (thickness * 0.7);
        path.lineTo(size.width - w, t * size.height);
      }
      for (int i = 0; i <= 120; i++) {
        final t = i / 120;
        final w = sin(t * pi * waveFreq + progress * pi * 4).abs() * (thickness * 0.7);
        path.lineTo(size.width * (1 - t), size.height - w);
      }
      for (int i = 0; i <= 160; i++) {
        final t = i / 160;
        final w = sin(t * pi * (waveFreq + 6) + progress * pi * 4).abs() * (thickness * 0.7);
        path.lineTo(w, size.height * (1 - t));
      }
      path.close();
      canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: transparency));
      canvas.drawPath(path, paint);
      canvas.restore();
    } else {
      final paint = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: transparency));
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(thickness / 2), const Radius.circular(24)), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CoolEdgePainter old) => true;
}

class MeTabScreen extends StatelessWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final int coolMode;
  final int coolCombo;
  final double coolThick;
  final double coolTrans;
  final double coolSpeed;
  final Function(Color, String?, double, double) onSaveTheme;
  final Function(int, int, double, double, double) onSaveCool;
  final VoidCallback onRefresh;

  const MeTabScreen({
    super.key,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.coolMode,
    required this.coolCombo,
    required this.coolThick,
    required this.coolTrans,
    required this.coolSpeed,
    required this.onSaveTheme,
    required this.onSaveCool,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
      children: [
        _card(context, Icons.palette_outlined, 'Theme', () => Navigator.push(context, MaterialPageRoute(builder: (_) => ThemeEditorScreen(accent: accent, wall: wall, opacity: op, blur: bl, onSave: onSaveTheme)))),
        const SizedBox(height: 12),
        _card(context, Icons.auto_awesome, 'Cool Mode (Edge Lighting)', () => Navigator.push(context, MaterialPageRoute(builder: (_) => CoolModeEditorScreen(mode: coolMode, combo: coolCombo, thick: coolThick, trans: coolTrans, speed: coolSpeed, onSave: onSaveCool)))),
        const SizedBox(height: 12),
        _card(context, Icons.lock_outline, 'Privacy Folder', () async {
          bool ok = false;
          try { ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock Privacy Folder'); } catch (_) { ok = true; }
          if (ok && context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => PrivacyVaultScreen(accent: accent)));
        }),
        const SizedBox(height: 12),
        _card(context, Icons.refresh_rounded, 'Refresh Media', () {
          onRefresh();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Scanning all videos & songs...'), backgroundColor: accent));
        }),
      ],
    );
  }

  Widget _card(BuildContext context, IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      tileColor: Colors.white.withValues(alpha: 0.08),
      leading: Icon(icon, color: accent, size: 26),
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right, color: Colors.white54),
    );
  }
}

class CoolModeEditorScreen extends StatefulWidget {
  final int mode;
  final int combo;
  final double thick;
  final double trans;
  final double speed;
  final Function(int, int, double, double, double) onSave;
  const CoolModeEditorScreen({super.key, required this.mode, required this.combo, required this.thick, required this.trans, required this.speed, required this.onSave});
  @override
  State<CoolModeEditorScreen> createState() => _CoolModeEditorScreenState();
}

class _CoolModeEditorScreenState extends State<CoolModeEditorScreen> {
  late int _m;
  late int _c;
  late double _th;
  late double _tr;
  late double _sp;
  int _tab = 0;

  static const List<List<Color>> combos = [
    [Color(0xFF424242), Color(0xFF2979FF), Color(0xFFFF1744)],
    [Color(0xFF7C4DFF), Color(0xFFFF4081), Color(0xFF40C4FF)],
    [Color(0xFF69F0AE), Color(0xFF448AFF), Color(0xFFFFFF00)],
    [Color(0xFFFF5252), Color(0xFFFFAB40), Color(0xFFFFD740)],
    [Color(0xFF651FFF), Color(0xFF2979FF), Color(0xFF18FFFF)],
    [Color(0xFFFF6E40), Color(0xFF2979FF), Color(0xFF1DE9B6)],
  ];

  @override
  void initState() {
    super.initState();
    _m = widget.mode;
    _c = widget.combo;
    _th = widget.thick;
    _tr = widget.trans;
    _sp = widget.speed;
  }

  @override
  Widget build(BuildContext context) {
    return CoolEdgeOverlay(
      mode: _m,
      colors: combos[_c % combos.length],
      thickness: _th,
      transparency: _tr,
      speed: _sp,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Cool Mode')),
        body: Column(
          children: [
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _modeCard(0, 'Off', Icons.block),
                _modeCard(1, 'All Round', Icons.waves),
                _modeCard(2, 'Season Line', Icons.border_outer),
              ],
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              decoration: const BoxDecoration(color: Color(0xFF1E1E1E), borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: ['Color', 'Height', 'Transparency', 'Speed'].asMap().entries.map((e) {
                      final sel = _tab == e.key;
                                            return GestureDetector(
                        onTap: () => setState(() => _tab = e.key),
                        child: Column(
                          children: [
                            Text(e.value, style: TextStyle(fontWeight: FontWeight.bold, color: sel ? Colors.white : Colors.white54)),
                            const SizedBox(height: 4),
                            Container(width: 24, height: 3, color: sel ? Colors.white : Colors.transparent),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  if (_tab == 0)
                    SizedBox(
                      height: 54,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: combos.length,
                        itemBuilder: (_, i) {
                          final sel = _c == i;
                          return GestureDetector(
                            onTap: () => setState(() { _c = i; if (_m == 0) _m = 1; }),
                            child: Container(
                              margin: const EdgeInsets.only(right: 12),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(color: const Color(0xFF2B2B2B), borderRadius: BorderRadius.circular(30)),
                              child: Row(
                                children: [
                                  ...combos[i].map((col) => Container(width: 24, height: 24, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)))),
                                  const SizedBox(width: 8),
                                  Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked, color: sel ? const Color(0xFFFF1744) : Colors.white54, size: 22),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else if (_tab == 1)
                    Slider(activeColor: const Color(0xFFFF1744), min: 3.0, max: 16.0, value: _th, onChanged: (v) => setState(() => _th = v))
                  else if (_tab == 2)
                    Slider(activeColor: const Color(0xFFFF1744), min: 0.2, max: 1.0, value: _tr, onChanged: (v) => setState(() => _tr = v))
                  else
                    Slider(activeColor: const Color(0xFFFF1744), min: 0.4, max: 2.5, value: _sp, onChanged: (v) => setState(() => _sp = v)),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, color: Colors.white),
                        label: const Text('Reset', style: TextStyle(color: Colors.white)),
                        onPressed: () => setState(() { _m = 0; _c = 0; _th = 7.0; _tr = 0.9; _sp = 1.0; }),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF1744), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)), padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 12)),
                        onPressed: () {
                          widget.onSave(_m, _c, _th, _tr, _sp);
                          Navigator.pop(context);
                        },
                        child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeCard(int val, String label, IconData icon) {
    final sel = _m == val;
    return GestureDetector(
      onTap: () => setState(() => _m = val),
      child: Container(
        width: 105, height: 135,
        decoration: BoxDecoration(
          color: const Color(0xFF1F1F1F),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: sel ? const Color(0xFFFF1744) : Colors.white12, width: 2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 36, color: sel ? const Color(0xFFFF1744) : Colors.white70),
            const SizedBox(height: 12),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: sel ? Colors.white : Colors.white70)),
          ],
        ),
      ),
    );
  }
}

class ThemeEditorScreen extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double opacity;
  final double blur;
  final Function(Color, String?, double, double) onSave;
  const ThemeEditorScreen({super.key, required this.accent, required this.wall, required this.opacity, required this.blur, required this.onSave});
  @override
  State<ThemeEditorScreen> createState() => _ThemeEditorScreenState();
}

class _ThemeEditorScreenState extends State<ThemeEditorScreen> {
  late Color _c;
  String? _w;
  late double _op;
  late double _bl;
  List<Color> _palette = [
    const Color(0xFF00E676), const Color(0xFF2979FF), const Color(0xFFFF1744),
    const Color(0xFFFF9100), const Color(0xFFD500F9), const Color(0xFF00E5FF),
    const Color(0xFFFFEA00), const Color(0xFFFFFFFF), const Color(0xFF90A4AE),
  ];

  @override
  void initState() {
    super.initState();
    _c = widget.accent;
    _w = widget.wall;
    _op = widget.opacity;
    _bl = widget.blur;
    if (_w != null) _extractColors(_w!);
  }

  Future<void> _extractColors(String path) async {
    try {
      final pg = await PaletteGenerator.fromImageProvider(ResizeImage(FileImage(File(path)), width: 120), maximumColorCount: 8);
      final extracted = pg.colors.toList();
      if (extracted.isNotEmpty && mounted) {
        setState(() {
          _palette = [...extracted, const Color(0xFF00E676), const Color(0xFF2979FF), const Color(0xFFFF1744), const Color(0xFFFFFFFF)].take(10).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _pickAndCrop() async {
    final p = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (p == null) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    final cropped = await ImageCropper().cropImage(
      sourcePath: p.path,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Adjust & Crop',
          toolbarColor: Colors.black,
          statusBarColor: Colors.black,
          cropFrameColor: Colors.black,
          backgroundColor: Colors.black,
          activeControlsWidgetColor: _c,
          toolbarWidgetColor: Colors.white,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
        ),
      ],
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (cropped == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final saved = await File(cropped.path).copy('\({dir.path}/wall_\){DateTime.now().millisecondsSinceEpoch}.jpg');
    setState(() => _w = saved.path);
    await _extractColors(saved.path);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF141414),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Customize', style: TextStyle(fontSize: 18)),
        actions: [
          TextButton(
            onPressed: () { widget.onSave(_c, _w, _op, _bl); Navigator.pop(context); },
            child: Text('Confirm', style: TextStyle(color: _c, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 52, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white24, width: 2),
                color: const Color(0xFF1E1E1E),
                image: _w != null ? DecorationImage(image: ResizeImage(FileImage(File(_w!)), width: 480), fit: BoxFit.cover) : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: _bl, sigmaY: _bl),
                  child: Container(
                    color: Colors.black.withValues(alpha: _w != null ? _op : 0.0),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PLAYit', style: TextStyle(color: _c, fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Text('Video', style: TextStyle(color: _c, fontSize: 11, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 10),
                          const Text('Folder', style: TextStyle(color: Colors.white60, fontSize: 11)),
                          const SizedBox(width: 10),
                          const Text('Playlist', style: TextStyle(color: Colors.white60, fontSize: 11)),
                        ]),
                        const SizedBox(height: 16),
                        for (int i = 1; i <= 3; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                                                        child: Row(children: [
                              Container(width: 48, height: 30, decoration: BoxDecoration(color: _c.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(6)), child: Icon(Icons.play_arrow, color: _c, size: 16)),
                              const SizedBox(width: 8),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Sample Video \$i.mp4', style: const TextStyle(fontSize: 10)),
                                Text('Anime', style: TextStyle(fontSize: 9, color: _c)),
                              ])),
                            ]),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          OutlinedButton(
            onPressed: _pickAndCrop,
            style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 10), child: Text('Change background', style: TextStyle(color: Colors.white))),
          ),
          if (_w != null)
            TextButton(onPressed: () => setState(() => _w = null), child: const Text('Remove Wallpaper', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('Color', style: TextStyle(color: Colors.white70)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: _palette.map((col) => GestureDetector(
                            onTap: () => setState(() => _c = col),
                            child: Container(
                              margin: const EdgeInsets.only(right: 10),
                              width: 32, height: 32,
                              decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: Border.all(color: _c == col ? Colors.white : Colors.transparent, width: 2.5)),
                            ),
                          )).toList(),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(children: [const SizedBox(width: 85, child: Text('Transparency')), Expanded(child: Slider(activeColor: _c, min: 0.1, max: 0.9, value: _op, onChanged: (v) => setState(() => _op = v)))]),
                Row(children: [const SizedBox(width: 85, child: Text('Blurry')), Expanded(child: Slider(activeColor: _c, min: 0.0, max: 15.0, value: _bl, onChanged: (v) => setState(() => _bl = v)))]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PrivacyVaultScreen extends StatefulWidget {
  final Color accent;
  const PrivacyVaultScreen({super.key, required this.accent});
  @override
  State<PrivacyVaultScreen> createState() => _PrivacyVaultScreenState();
}

class _PrivacyVaultScreenState extends State<PrivacyVaultScreen> {
  List<String> _paths = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() => _paths = p.getStringList('vault') ?? []);
  }

  Future<void> _add() async {
    final res = await PhotoManager.getAssetPathList(type: RequestType.video);
    if (res.isEmpty) return;
    final vids = await res.first.getAssetListRange(start: 0, end: 100);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView.builder(
        itemCount: vids.length,
        itemBuilder: (_, i) => ListTile(
          title: Text(vids[i].title ?? 'Video'),
          onTap: () async {
            final f = await vids[i].file;
            if (f != null) {
              final dir = await getApplicationDocumentsDirectory();
              final dest = '\({dir.path}/vault_\){DateTime.now().millisecondsSinceEpoch}.mp4';
              await f.copy(dest);
              final p = await SharedPreferences.getInstance();
              _paths.add(dest);
              await p.setStringList('vault', _paths);
              if (mounted) { setState(() {}); Navigator.pop(context); }
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Folder')),
      floatingActionButton: FloatingActionButton(backgroundColor: widget.accent, onPressed: _add, child: const Icon(Icons.add, color: Colors.black)),
      body: _paths.isEmpty
          ? const Center(child: Text('Koi private video nahi hai. + dabakar add karein.'))
          : ListView.builder(
              itemCount: _paths.length,
              itemBuilder: (_, i) => ListTile(
                leading: Icon(Icons.lock, color: widget.accent),
                title: Text('Private Video \${i + 1}'),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: File(_paths[i]), title: 'Private Video \${i + 1}', accent: widget.accent))),
              ),
            ),
    );
  }
}
