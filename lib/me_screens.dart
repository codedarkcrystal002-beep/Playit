import 'dart:io';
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

class MeTabScreen extends StatelessWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Function(Color, String?, double, double) onSaveTheme;
  final VoidCallback onRefresh;

  const MeTabScreen({
    super.key,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.onSaveTheme,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
      children: [
        _card(context, Icons.palette_outlined, 'Theme', () => Navigator.push(context, MaterialPageRoute(builder: (_) => ThemeEditorScreen(accent: accent, wall: wall, opacity: op, blur: bl, onSave: onSaveTheme)))),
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
    String finalPath = cropped.path;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final saved = await File(cropped.path).copy('${dir.path}/wall_${DateTime.now().millisecondsSinceEpoch}.jpg');
      finalPath = saved.path;
    } catch (_) {}
    if (mounted) setState(() => _w = finalPath);
    await _extractColors(finalPath);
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
                                Text('Sample Video $i.mp4', style: const TextStyle(fontSize: 10)),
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
              final dest = '${dir.path}/vault_${DateTime.now().millisecondsSinceEpoch}.mp4';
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
                title: Text('Private Video ${i + 1}'),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: File(_paths[i]), title: 'Private Video ${i + 1}', accent: widget.accent))),
              ),
            ),
    );
  }
}
