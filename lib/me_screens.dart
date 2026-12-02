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
    
