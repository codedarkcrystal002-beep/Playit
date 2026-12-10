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

class MeTabScreen extends StatefulWidget {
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
  State<MeTabScreen> createState() => _MeTabScreenState();
}

class _MeTabScreenState extends State<MeTabScreen> {
  String _captureDir = '/storage/emulated/0/Pictures/PLAYit';

  @override
  void initState() {
    super.initState();
    _loadCaptureDir();
  }

  Future<void> _loadCaptureDir() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => _captureDir = p.getString('capture_dir') ?? '/storage/emulated/0/Pictures/PLAYit');
    }
  }

  Future<void> _pickCaptureFolder() async {
    Directory currentDir = Directory('/storage/emulated/0');
    if (!await currentDir.exists()) currentDir = Directory('/');
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) {
          List<Directory> dirs = [];
          try {
            dirs = currentDir.listSync().whereType<Directory>().where((d) => !d.path.split('/').last.startsWith('.')).toList()
              ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
          } catch (_) {}
          return AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            title: const Text('Frame Capture Folder', style: TextStyle(fontSize: 17)),
            content: SizedBox(
              width: 340, height: 320,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Current: ${currentDir.path}', style: TextStyle(fontSize: 11, color: widget.accent)),
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.reply, color: widget.accent),
                    title: const Text('Folder up'),
                    onTap: () {
                      if (currentDir.path != '/storage/emulated/0' && currentDir.parent.path != currentDir.path) {
                        setSt(() => currentDir = currentDir.parent);
                      }
                    },
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: dirs.length,
                      itemBuilder: (_, i) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.folder, color: Colors.white),
                        title: Text(dirs[i].path.split('/').last),
                        onTap: () => setSt(() => currentDir = dirs[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: widget.accent),
                onPressed: () async {
                  final p = await SharedPreferences.getInstance();
                  await p.setString('capture_dir', currentDir.path);
                  setState(() => _captureDir = currentDir.path);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Select This Folder', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
      children: [
        _card(context, Icons.palette_outlined, 'Theme', null, () => Navigator.push(context, MaterialPageRoute(builder: (_) => ThemeEditorScreen(accent: widget.accent, wall: widget.wall, opacity: widget.op, blur: widget.bl, onSave: widget.onSaveTheme)))),
        const SizedBox(height: 12),
        _card(context, Icons.lock_outline, 'Privacy Folder', null, () => Navigator.push(context, MaterialPageRoute(builder: (_) => PrivacyAuthScreen(accent: widget.accent, wall: widget.wall, op: widget.op, bl: widget.bl, onRefreshMain: widget.onRefresh)))),
        const SizedBox(height: 12),
        _card(context, Icons.delete_outline, 'Recycle Bin', null, () => Navigator.push(context, MaterialPageRoute(builder: (_) => RecycleBinScreen(accent: widget.accent, wall: widget.wall, op: widget.op, bl: widget.bl, onRefreshMain: widget.onRefresh)))),
        const SizedBox(height: 12),
        _card(context, Icons.content_cut, 'Frame Capture Folder', _captureDir.replaceFirst('/storage/emulated/0', 'Internal Storage'), _pickCaptureFolder),
      ],
    );
  }

  Widget _card(BuildContext context, IconData icon, String title, String? sub, VoidCallback onTap) {
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      tileColor: Colors.white.withValues(alpha: 0.08),
      leading: Icon(icon, color: widget.accent, size: 26),
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
      subtitle: sub != null ? Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white60)) : null,
      trailing: const Icon(Icons.chevron_right, color: Colors.white54),
    );
  }
}


class RecycleBinScreen extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final VoidCallback onRefreshMain;
  const RecycleBinScreen({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.onRefreshMain});
  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  List<String> _items = []; // format: "path|origDir|name|isVid"

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() => _items = p.getStringList('recycle_bin') ?? []);
  }

  Future<void> _restore(int idx) async {
    final parts = _items[idx].split('|');
    if (parts.length < 4) return;
    final binFile = File(parts[0]);
    final destPath = '${parts[1]}/${parts[2]}';
    try {
      if (await binFile.exists()) {
        await binFile.copy(destPath);
        await binFile.delete();
        await PhotoManager.editor.saveVideo(File(destPath), title: parts[2]);
      }
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    _items.removeAt(idx);
    await p.setStringList('recycle_bin', _items);
    widget.onRefreshMain();
    setState(() {});
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Restored successfully'), backgroundColor: widget.accent));
  }

  Future<void> _deletePerm(int idx) async {
    final parts = _items[idx].split('|');
    try {
      final f = File(parts[0]);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    _items.removeAt(idx);
    await p.setStringList('recycle_bin', _items);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF121212), image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: widget.bl, sigmaY: widget.bl),
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.op : 0.0),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: const Text('Recycle Bin'),
            actions: [
              if (_items.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    for (int i = _items.length - 1; i >= 0; i--) { await _deletePerm(i); }
                  },
                  child: const Text('Empty', style: TextStyle(color: Colors.redAccent)),
                ),
            ],
          ),
          body: _items.isEmpty
              ? const Center(child: Text('Recycle Bin is empty', style: TextStyle(color: Colors.white70)))
              : ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (_, i) {
                    final parts = _items[i].split('|');
                    final name = parts.length > 2 ? parts[2] : 'Deleted File';
                    final isVid = parts.length > 3 && parts[3] == '1';
                    return ListTile(
                      leading: Icon(isVid ? Icons.video_file : Icons.audio_file, color: widget.accent),
                      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: Icon(Icons.restore, color: widget.accent), tooltip: 'Restore', onPressed: () => _restore(i)),
                          IconButton(icon: const Icon(Icons.delete_forever, color: Colors.redAccent), tooltip: 'Delete Forever', onPressed: () => _deletePerm(i)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class PrivacyAuthScreen extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final VoidCallback onRefreshMain;
  const PrivacyAuthScreen({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.onRefreshMain});
  @override
  State<PrivacyAuthScreen> createState() => _PrivacyAuthScreenState();
}

class _PrivacyAuthScreenState extends State<PrivacyAuthScreen> {
  String? _pin;
  String? _pattern;
  String? _email;
  int _lockType = 0; // 0: PIN, 1: Pattern, 2: Fingerprint, 3: Face Lock
  int _setupStep = 0; // 0: Enter/Set PIN, 1: Add Email Recovery
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  List<int> _patternNodes = [];

  @override
  void initState() { super.initState(); _loadLock(); }

  Future<void> _loadLock() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _pin = p.getString('priv_pin');
      _pattern = p.getString('priv_pat');
      _email = p.getString('priv_email');
      _lockType = p.getInt('priv_type') ?? 0;
    });
    if (_pin != null && (_lockType == 2 || _lockType == 3)) _tryBiometric();
  }

  Future<void> _tryBiometric() async {
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock Privacy Folder');
      if (ok && mounted) _openVault();
    } catch (_) {}
  }

  void _openVault() {
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PrivacyVaultScreen(accent: widget.accent, wall: widget.wall, op: widget.op, bl: widget.bl, onRefreshMain: widget.onRefreshMain)));
  }

  Future<void> _saveSetup() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('priv_pin', _pin!);
    if (_pattern != null) await p.setString('priv_pat', _pattern!);
    await p.setString('priv_email', _emailCtrl.text.trim());
    await p.setInt('priv_type', _lockType);
    _openVault();
  }

  void _forgotPin() {
    if (_email == null || _email!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No recovery email linked')));
      return;
    }
    final ec = TextEditingController();
    final code = (1000 + Random().nextInt(9000)).toString();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('PIN Recovery via Email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Enter your linked email ($_email) to reset PIN:', style: const TextStyle(fontSize: 13, color: Colors.white70)),
            const SizedBox(height: 10),
            TextField(controller: ec, decoration: const InputDecoration(hintText: 'Enter Email Address')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              if (ec.text.trim().toLowerCase() == _email!.toLowerCase()) {
                final p = await SharedPreferences.getInstance();
                await p.setString('priv_pin', code);
                if (ctx.mounted) Navigator.pop(ctx);
                                setState(() { _pin = code; _lockType = 0; });
                if (mounted) {
                  showDialog(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      backgroundColor: Colors.black,
                      title: const Text('PIN Reset Successful'),
                      content: Text('Your new recovery PIN is: $code'),
                      actions: [TextButton(onPressed: () => Navigator.pop(dCtx), child: Text('OK', style: TextStyle(color: widget.accent)))],
                    ),
                  );
                }
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email does not match')));
              }
            },
            child: Text('Recover', style: TextStyle(color: widget.accent)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF121212), image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: widget.bl, sigmaY: widget.bl),
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.op : 0.0),
          appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, title: const Text('Privacy Lock')),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: _pin == null
                ? (_setupStep == 0
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Set 4-Digit Privacy PIN', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 20),
                          TextField(
                            controller: _pinCtrl,
                            maxLength: 4,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 24, letterSpacing: 12),
                            decoration: InputDecoration(hintText: '8073', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: widget.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                              onPressed: () {
                                if (_pinCtrl.text.trim().length == 4) {
                                  setState(() { _pin = _pinCtrl.text.trim(); _setupStep = 1; });
                                }
                              },
                              child: const Text('Next', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Add Email for PIN recovery', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                          const SizedBox(height: 10),
                          Text('Your PIN is $_pin', style: const TextStyle(fontSize: 16, color: Colors.white70)),
                          const SizedBox(height: 24),
                          TextField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              hintText: 'Enter Address',
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.greenAccent)),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: widget.accent, width: 2)),
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: 220, height: 48,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: widget.accent.withValues(alpha: 0.85), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                              onPressed: _saveSetup,
                              child: const Text('Continue', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
                            ),
                          ),
                        ],
                      ))
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          _lockChip(0, Icons.pin, 'PIN'),
                          _lockChip(1, Icons.pattern, 'Pattern'),
                          _lockChip(2, Icons.fingerprint, 'Fingerprint'),
                          _lockChip(3, Icons.face, 'Face Lock'),
                        ],
                      ),
                      const SizedBox(height: 28),
                      
                                            if (_lockType == 0) ...[
                        TextField(
                          controller: _pinCtrl,
                          maxLength: 4,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 24, letterSpacing: 12),
                          decoration: InputDecoration(hintText: 'Enter PIN', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                          onChanged: (v) {
                            if (v.trim() == _pin?.trim()) _openVault();
                          },
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: 180, height: 44,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: widget.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                            onPressed: () {
                              if (_pinCtrl.text.trim() == _pin?.trim()) {
                                _openVault();
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incorrect PIN')));
                              }
                            },
                            child: const Text('Unlock', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                            
                          ),
                        ),
                      ] else if (_lockType == 1) ...[
                                              
                        const Text('Tap 4 dots in order to unlock pattern', style: TextStyle(color: Colors.white70)),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 220, height: 220,
                          child: GridView.builder(
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 20, mainAxisSpacing: 20),
                            itemCount: 9,
                            itemBuilder: (_, idx) {
                              final sel = _patternNodes.contains(idx);
                              return GestureDetector(
                                onTap: () async {
                                  if (!sel) setState(() => _patternNodes.add(idx));
                                  if (_patternNodes.length == 4) {
                                    final entered = _patternNodes.join('-');
                                    if (_pattern == null) {
                                      final p = await SharedPreferences.getInstance();
                                      await p.setString('priv_pat', entered);
                                      _pattern = entered;
                                      _openVault();
                                    } else if (entered == _pattern) {
                                      _openVault();
                                    } else {
                                      setState(() => _patternNodes.clear());
                                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wrong Pattern')));
                                    }
                                  }
                                },
                                child: CircleAvatar(backgroundColor: sel ? widget.accent : Colors.white24, child: const CircleAvatar(radius: 6, backgroundColor: Colors.black)),
                              );
                            },
                          ),
                        ),
                      ] else ...[
                        IconButton(icon: Icon(_lockType == 2 ? Icons.fingerprint : Icons.face, size: 72, color: widget.accent), onPressed: _tryBiometric),
                        const SizedBox(height: 10),
                        Text(_lockType == 2 ? 'Tap Fingerprint to Unlock' : 'Tap Face Lock to Unlock'),
                      ],
                      const SizedBox(height: 20),
                                            const SizedBox(height: 16),
                      TextButton.icon(
                        icon: Icon(Icons.email_outlined, size: 18, color: widget.accent),
                        label: Text(_email == null || _email!.isEmpty ? 'Set Email for PIN recovery' : 'Change Recovery Email', style: TextStyle(color: widget.accent)),
                        onPressed: () {
                          _emailCtrl.text = _email ?? '';
                          showDialog(
                            context: context,
                            builder: (dCtx) => AlertDialog(
                              backgroundColor: Colors.black,
                              title: const Text('Add Email for PIN recovery'),
                              content: TextField(controller: _emailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: 'Enter Address')),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                                TextButton(
                                  onPressed: () async {
                                    final em = _emailCtrl.text.trim();
                                    if (em.isNotEmpty) {
                                      final p = await SharedPreferences.getInstance();
                                      await p.setString('priv_email', em);
                                      setState(() => _email = em);
                                    }
                                    if (dCtx.mounted) Navigator.pop(dCtx);
                                  },
                                  child: Text('Save', style: TextStyle(color: widget.accent)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      
                      TextButton(onPressed: _forgotPin, child: Text('Forgot PIN? (Recover via Email)', style: TextStyle(color: widget.accent))),
                    ],
                  ),
        class _PrivacyAuthScreenState extends State<PrivacyAuthScreen> {
  String? _pin;
  String? _pattern;
  int _lockType = 0; // 0: PIN, 1: Pattern, 2: Fingerprint, 3: Face Lock
  final TextEditingController _pinCtrl = TextEditingController();
  final List<int> _patternNodes = [];
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    _loadLock();
  }

  Future<void> _loadLock() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _pin = p.getString('priv_pin');
      _pattern = p.getString('priv_pat');
      _lockType = p.getInt('priv_type') ?? 0;
    });
    if (_pin != null && (_lockType == 2 || _lockType == 3)) {
      _tryBiometric();
    }
  }

  Future<void> _tryBiometric() async {
    try {
      final canCheck = await _auth.canCheckBiometrics || await _auth.isDeviceSupported();
      if (!canCheck) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Biometric not set up in phone settings')),
          );
        }
        return;
      }
      final ok = await _auth.authenticate(
        localizedReason: _lockType == 3 ? 'Scan Face to unlock Privacy Vault' : 'Scan Fingerprint to unlock Privacy Vault',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
      if (ok && mounted) _openVault();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Biometric error: $e')),
        );
      }
    }
  }

  void _openVault() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => PrivacyVaultScreen(
          accent: widget.accent,
          wall: widget.wall,
          op: widget.op,
          bl: widget.bl,
          onRefreshMain: widget.onRefreshMain,
        ),
      ),
    );
  }

  void _onPatternNodeTouch(int idx) async {
    if (_patternNodes.contains(idx)) return;
    setState(() => _patternNodes.add(idx));
    if (_patternNodes.length == 4) {
      final entered = _patternNodes.join('-');
      final p = await SharedPreferences.getInstance();
      if (_pattern == null) {
        await p.setString('priv_pat', entered);
        _pattern = entered;
        if (mounted) _openVault();
      } else if (entered == _pattern) {
        if (mounted) _openVault();
      } else {
        Future.delayed(const Duration(milliseconds: 220), () {
          if (mounted) {
            setState(() => _patternNodes.clear());
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Wrong Pattern! Try again'), backgroundColor: Colors.redAccent),
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141810),
        image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null,
      ),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: widget.bl, sigmaY: widget.bl),
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.op : 0.0),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            centerTitle: true,
            title: const Text('Privacy Lock'),
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _pin == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 54, color: widget.accent),
                        const SizedBox(height: 14),
                        const Text(
                          'Set 4-Digit Privacy PIN',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: 220,
                          child: TextField(
                            controller: _pinCtrl,
                            maxLength: 4,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 26, letterSpacing: 12, fontWeight: FontWeight.bold),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: '••••',
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: Colors.white24),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: widget.accent, width: 2),
                              ),
                            ),
                            onChanged: (v) async {
                              if (v.trim().length == 4) {
                                final p = await SharedPreferences.getInstance();
                                await p.setString('priv_pin', v.trim());
                                await p.setInt('priv_type', 0);
                                _pin = v.trim();
                                _pinCtrl.clear();
                                if (mounted) _openVault();
                              }
                            },
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _lockChip(0, Icons.pin, 'PIN'),
                            _lockChip(1, Icons.pattern, 'Pattern'),
                            _lockChip(2, Icons.fingerprint, 'Fingerprint'),
                            _lockChip(3, Icons.face, 'Face Lock'),
                          ],
                        ),
                        const SizedBox(height: 32),
                        if (_lockType == 0) ...[
                          const Text(
                            'Enter 4-Digit PIN',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, color: Colors.white70),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: 220,
                            child: TextField(
                              controller: _pinCtrl,
                              maxLength: 4,
                              autofocus: true,
                              obscureText: true,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: '••••',
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Colors.white24),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: widget.accent, width: 2),
                                ),
                              ),
                              onChanged: (v) {
                                if (v.trim() == _pin?.trim()) {
                                  _openVault();
                                } else if (v.trim().length == 4) {
                                  _pinCtrl.clear();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Wrong PIN! Try again'), backgroundColor: Colors.redAccent),
                                  );
                                }
                              },
                            ),
                          ),
                        ] else if (_lockType == 1) ...[
                          Text(
                            _pattern == null ? 'Connect 4 dots to set Pattern' : 'Connect 4 dots to unlock',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 16, color: Colors.white70),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: 240,
                            height: 240,
                            child: GestureDetector(
                              onPanUpdate: (details) {
                                final box = details.localPosition;
                                const cell = 80.0;
                                

class PrivacyVaultScreen extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final VoidCallback onRefreshMain;
  const PrivacyVaultScreen({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.onRefreshMain});
  @override
  State<PrivacyVaultScreen> createState() => _PrivacyVaultScreenState();
}

class _PrivacyVaultScreenState extends State<PrivacyVaultScreen> {
  List<String> _entries = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() => _entries = p.getStringList('vault_v2') ?? []);
  }

  Future<void> _addMedia(bool isVid) async {
    final res = await PhotoManager.getAssetPathList(type: isVid ? RequestType.video : RequestType.audio);
    if (res.isEmpty) return;
    final items = await res.first.getAssetListRange(start: 0, end: 150);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      builder: (_) => ListView.builder(
        itemCount: items.length,
        itemBuilder: (_, i) => ListTile(
          leading: Icon(isVid ? Icons.video_library : Icons.music_note, color: widget.accent),
          title: Text(items[i].title ?? 'Media File', maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () async {
            final f = await items[i].file;
            if (f != null) {
              final dir = await getApplicationDocumentsDirectory();
              final vaultDir = Directory('${dir.path}/.private_vault');
              if (!await vaultDir.exists()) await vaultDir.create(recursive: true);
              final origName = f.path.split('/').last;
              final origDir = f.parent.path;
              final dest = '${vaultDir.path}/${DateTime.now().millisecondsSinceEpoch}_$origName';
              await f.copy(dest);
              try {
                await PhotoManager.editor.deleteWithIds([items[i].id]);
                if (await f.exists()) await f.delete();
              } catch (_) {}
              final p = await SharedPreferences.getInstance();
              _entries.add('$dest|$origDir|$origName|${isVid ? '1' : '0'}');
              await p.setStringList('vault_v2', _entries);
              widget.onRefreshMain();
              if (mounted) { setState(() {}); Navigator.pop(context); }
            }
          },
        ),
      ),
    );
  }

  Future<void> _unhide(int idx) async {
    final parts = _entries[idx].split('|');
    if (parts.length < 4) return;
    final vFile = File(parts[0]);
    final dest = '${parts[1]}/${parts[2]}';
    try {
      if (await vFile.exists()) {
        await vFile.copy(dest);
        await vFile.delete();
        if (parts[3] == '1') {
          await PhotoManager.editor.saveVideo(File(dest), title: parts[2]);
        }
      }
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    _entries.removeAt(idx);
    await p.setStringList('vault_v2', _entries);
    widget.onRefreshMain();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF121212), image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: widget.bl, sigmaY: widget.bl),
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.op : 0.0),
          appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('Privacy Folder')),
          floatingActionButton: FloatingActionButton(
            backgroundColor: widget.accent,
            child: const Icon(Icons.add, color: Colors.black),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                backgroundColor: Colors.black,
                builder: (ctx) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(leading: Icon(Icons.video_collection, color: widget.accent), title: const Text('Hide Video'), onTap: () { Navigator.pop(ctx); _addMedia(true); }),
                    ListTile(leading: Icon(Icons.library_music, color: widget.accent), title: const Text('Hide Music'), onTap: () { Navigator.pop(ctx); _addMedia(false); }),
                  ],
                ),
              );
            },
          ),
          body: _entries.isEmpty
              ? const Center(child: Text('No private files yet. Tap + to hide videos or music.'))
              : ListView.builder(
                  itemCount: _entries.length,
                  itemBuilder: (_, i) {
                    final parts = _entries[i].split('|');
                    final name = parts.length > 2 ? parts[2] : 'Private File';
                    final isVid = parts.length > 3 && parts[3] == '1';
                    return ListTile(
                      leading: Icon(isVid ? Icons.lock : Icons.music_note, color: widget.accent),
                      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(icon: const Icon(Icons.lock_open, color: Colors.white70), tooltip: 'Unhide', onPressed: () => _unhide(i)),
                      onTap: () {
                        if (isVid) {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: File(parts[0]), title: name, accent: widget.accent)));
                        } else {
                          GlobalAudio.player.setFilePath(parts[0]);
                          GlobalAudio.player.play();
                        }
                      },
                    );
                  },
                ),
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
