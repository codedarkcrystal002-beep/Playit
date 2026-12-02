import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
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

  const MeTabScreen({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.onSaveTheme, required this.onRefresh});

  Future<void> _openPrivacy(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    String? pin = p.getString('vault_pin');
    bool bioEnabled = p.getBool('vault_bio') ?? true;
    final auth = LocalAuthentication();

    if (pin == null) {
      if (!context.mounted) return;
      final ctrl = TextEditingController();
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Set 4-Digit Privacy PIN'),
          content: TextField(controller: ctrl, keyboardType: TextInputType.number, maxLength: 4, obscureText: true, decoration: const InputDecoration(hintText: 'Enter PIN')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black),
              onPressed: () async {
                if (ctrl.text.length == 4) {
                  await p.setString('vault_pin', ctrl.text);
                  pin = ctrl.text;
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (pin == null) return;
    }

    bool unlocked = false;
    if (bioEnabled) {
      try { unlocked = await auth.authenticate(localizedReason: 'Unlock Privacy Folder', options: const AuthenticationOptions(biometricOnly: false)); } catch (_) {}
    }

    if (!unlocked && context.mounted) {
      final ctrl = TextEditingController();
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enter Privacy PIN'),
          content: TextField(controller: ctrl, keyboardType: TextInputType.number, maxLength: 4, obscureText: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black), onPressed: () { if (ctrl.text == pin) { unlocked = true; Navigator.pop(ctx); } }, child: const Text('Unlock')),
          ],
        ),
      );
    }

    if (unlocked && context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => VaultScreen(accent: accent, folderName: 'private_vault', title: 'Privacy Folder')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _gridItem(Icons.download_outlined, 'Downloads', () => Navigator.push(context, MaterialPageRoute(builder: (_) => VaultScreen(accent: accent, folderName: 'downloads_box', title: 'Downloads')))),
            _gridItem(Icons.lock_outline, 'Privacy', () => _openPrivacy(context)),
            _gridItem(Icons.folder_open_outlined, 'Media Manage', onRefresh),
            _gridItem(Icons.checkroom_outlined, 'Theme', () => Navigator.push(context, MaterialPageRoute(builder: (_) => ThemeCustomizerScreen(accent: accent, wall: wall, opacity: op, blur: bl, onApply: onSaveTheme)))),
          ],
        ),
        const Divider(color: Colors.white24, height: 30),
        ListTile(leading: const Icon(Icons.settings_outlined, size: 28), title: const Text('Settings', style: TextStyle(fontSize: 16)), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsScreen(accent: accent)))),
        ListTile(leading: const Icon(Icons.delete_outline, size: 28), title: const Text('Recycle Bin', style: TextStyle(fontSize: 16)), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VaultScreen(accent: accent, folderName: 'recycle_bin', title: 'Recycle Bin')))),
      ],
    );
  }

  Widget _gridItem(IconData icon, String label, VoidCallback onTap) => InkWell(
    onTap: onTap,
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 32, color: Colors.white), const SizedBox(height: 8), Text(label, style: const TextStyle(fontSize: 13, color: Colors.white70))]),
  );
}

class VaultScreen extends StatefulWidget {
  final Color accent;
  final String folderName;
  final String title;
  const VaultScreen({super.key, required this.accent, required this.folderName, required this.title});
  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  List<File> _files = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final dir = await getApplicationDocumentsDirectory();
    final box = Directory('${dir.path}/${widget.folderName}');
    if (!await box.exists()) await box.create(recursive: true);
    setState(() => _files = box.listSync().whereType<File>().toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.folderName == 'private_vault')
            IconButton(
              icon: Icon(Icons.add_circle, color: widget.accent),
              onPressed: () async {
                final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
                if (picked == null) return;
                final dir = await getApplicationDocumentsDirectory();
                await File(picked.path).copy('${dir.path}/${widget.folderName}/${picked.name}');
                _load();
              },
            ),
        ],
      ),
      body: _files.isEmpty
          ? Center(child: Text('${widget.title} khali hai'))
          : ListView.builder(
              itemCount: _files.length,
              itemBuilder: (_, i) {
                final f = _files[i];
                final name = f.path.split('/').last;
                return ListTile(
                  leading: Icon(Icons.video_file, color: widget.accent),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_forever, color: Colors.redAccent), onPressed: () async { await f.delete(); _load(); }),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: f, title: name, accent: widget.accent))),
                );
              },
            ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  final Color accent;
  const SettingsScreen({super.key, required this.accent});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _bio = true;
  bool _autoNext = true;
  bool _hwDecode = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() { _bio = p.getBool('vault_bio') ?? true; _autoNext = p.getBool('auto_next') ?? true; _hwDecode = p.getBool('hw_decode') ?? true; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          SwitchListTile(title: const Text('Fingerprint & Face Lock'), value: _bio, activeThumbColor: widget.accent, onChanged: (v) async { final p = await SharedPreferences.getInstance(); await p.setBool('vault_bio', v); setState(() => _bio = v); }),
          SwitchListTile(title: const Text('Auto Play Next'), value: _autoNext, activeThumbColor: widget.accent, onChanged: (v) async { final p = await SharedPreferences.getInstance(); await p.setBool('auto_next', v); setState(() => _autoNext = v); }),
          SwitchListTile(title: const Text('Hardware Decoder (HW+)'), value: _hwDecode, activeThumbColor: widget.accent, onChanged: (v) async { final p = await SharedPreferences.getInstance(); await p.setBool('hw_decode', v); setState(() => _hwDecode = v); }),
          ListTile(title: const Text('Reset Privacy PIN'), leading: Icon(Icons.pin, color: widget.accent), onTap: () async { final p = await SharedPreferences.getInstance(); await p.remove('vault_pin'); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN Reset ho gaya!'))); }),
        ],
      ),
    );
  }
}

class ThemeCustomizerScreen extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double opacity;
  final double blur;
  final Function(Color, String?, double, double) onApply;
  const ThemeCustomizerScreen({super.key, required this.accent, required this.wall, required this.opacity, required this.blur, required this.onApply});
  @override
  State<ThemeCustomizerScreen> createState() => _ThemeCustomizerScreenState();
}

class _ThemeCustomizerScreenState extends State<ThemeCustomizerScreen> {
  late Color _c;
  String? _w;
  late double _op;
  late double _bl;
  List<Color> _dynamicColors = [];

  @override
  void initState() {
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
      final pg = await PaletteGenerator.fromImageProvider(FileImage(File(path)), maximumColorCount: 8);
      final extracted = pg.colors.toList();
      if (extracted.isNotEmpty && mounted) {
        setState(() { _dynamicColors = extracted; _c = extracted.first; });
      }
    } catch (_) {}
  }

  Future<void> _pickAndCrop() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Adjust & Crop',
          toolbarColor: Colors.black,
          toolbarWidgetColor: Colors.white,
          backgroundColor: Colors.black,
          activeControlsWidgetColor: Colors.grey,
          dimmedLayerColor: Colors.black,
          lockAspectRatio: false,
        ),
      ],
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (cropped != null) {
      setState(() => _w = cropped.path);
      await _extractColors(cropped.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseColors = [const Color(0xFFE57373), const Color(0xFFB71C1C), const Color(0xFFBCAAA4), const Color(0xFFFF5252), const Color(0xFFFF7043), const Color(0xFFFFA726), const Color(0xFFFFCA28), const Color(0xFF9CCC65), const Color(0xFF00E676)];
    final allColors = [..._dynamicColors, ...baseColors];
    return Scaffold(
      backgroundColor: _c.withValues(alpha: 0.25),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Customize Theme', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [TextButton(onPressed: () { widget.onApply(_c, _w, _op, _bl); Navigator.pop(context); }, child: const Text('confirm', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)))],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 36, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFF121212), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24, width: 2), image: _w != null ? DecorationImage(image: FileImage(File(_w!)), fit: BoxFit.cover) : null),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: _bl, sigmaY: _bl),
                  child: Container(
                    color: Colors.black.withValues(alpha: _op),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PLAYit', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _c)),
                        const SizedBox(height: 12),
                        Row(children: [Text('Video', style: TextStyle(color: _c, fontWeight: FontWeight.bold)), const SizedBox(width: 15), const Text('Folder', style: TextStyle(color: Colors.white70)), const SizedBox(width: 15), const Text('Playlist', style: TextStyle(color: Colors.white70))]),
                        const Divider(),
                        Expanded(
                          child: ListView.builder(
                            itemCount: 3,
                            itemBuilder: (_, i) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Container(width: 60, height: 40, decoration: BoxDecoration(color: _c.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(6)), child: Icon(Icons.play_arrow, color: _c)),
                              title: Text('Sample Video ${i + 1}.mp4', style: const TextStyle(fontSize: 12)),
                              subtitle: Text('📁 Anime', style: TextStyle(fontSize: 10, color: _c)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          OutlinedButton(style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 10)), onPressed: _pickAndCrop, child: const Text('Change background', style: TextStyle(color: Colors.white))),
          if (_w != null) TextButton(onPressed: () => setState(() { _w = null; _dynamicColors = []; }), child: const Text('Remove Wallpaper', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.black45,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_dynamicColors.isNotEmpty) const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('✨ Dynamic Wallpaper Colors', style: TextStyle(fontSize: 12, color: Colors.white70))),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text('Color  ', style: TextStyle(fontWeight: FontWeight.bold)),
                      ...allColors.map((col) => GestureDetector(
                        onTap: () => setState(() => _c = col),
                        child: Container(margin: const EdgeInsets.symmetric(horizontal: 5), child: CircleAvatar(radius: 15, backgroundColor: col, child: _c.toARGB32() == col.toARGB32() ? const Icon(Icons.check, size: 16, color: Colors.white) : null)),
                      )),
                    ],
                  ),
                ),
                Row(children: [const SizedBox(width: 95, child: Text('Transparency')), Expanded(child: Slider(activeColor: Colors.white, value: _op, min: 0.1, max: 0.9, onChanged: (v) => setState(() => _op = v)))]),
                Row(children: [const SizedBox(width: 95, child: Text('Blurry')), Expanded(child: Slider(activeColor: Colors.white, value: _bl, min: 0.0, max: 15.0, onChanged: (v) => setState(() => _bl = v)))]),
              ],
            ),
          ),
        ],
      ),
    );
  }
  }
  
