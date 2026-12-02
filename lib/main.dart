import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MyPlayitApp());

class MyPlayitApp extends StatefulWidget {
  const MyPlayitApp({super.key});
  @override
  State<MyPlayitApp> createState() => _MyPlayitAppState();
}

class _MyPlayitAppState extends State<MyPlayitApp> {
  Color _accent = const Color(0xFF00E676);
  bool _dark = true;
  String? _wall;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _accent = Color(p.getInt('c') ?? 0xFF00E676);
      _dark = p.getBool('d') ?? true;
      _wall = p.getString('w');
    });
  }

  Future<void> _save(Color c, bool d, String? w) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('c', c.toARGB32());
    await p.setBool('d', d);
    w != null ? await p.setString('w', w) : await p.remove('w');
    setState(() { _accent = c; _dark = d; _wall = w; });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PLAYit Pro',
      debugShowCheckedModeBanner: false,
      theme: (_dark ? ThemeData.dark() : ThemeData.light()).copyWith(
        primaryColor: _accent,
        colorScheme: (_dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(primary: _accent, secondary: _accent),
      ),
      home: HomeScreen(accent: _accent, dark: _dark, wall: _wall, onSave: _save),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final Color accent;
  final bool dark;
  final String? wall;
  final Function(Color, bool, String?) onSave;
  const HomeScreen({super.key, required this.accent, required this.dark, required this.wall, required this.onSave});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _loading = true);
    await [Permission.videos, Permission.audio, Permission.storage].request();
    final ps = await PhotoManager.requestPermissionExtend();
    if (ps.isAuth || ps.hasAccess) {
      final vp = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true);
      if (vp.isNotEmpty) _videos = await vp.first.getAssetListRange(start: 0, end: 500);
      final ap = await PhotoManager.getAssetPathList(type: RequestType.audio, onlyAll: true);
      if (ap.isNotEmpty) _audios = await ap.first.getAssetListRange(start: 0, end: 500);
    }
    setState(() => _loading = false);
  }

  void _themeMenu() {
    final colors = [const Color(0xFF00E676), const Color(0xFF00B0FF), const Color(0xFFD500F9), const Color(0xFFFF3D00), const Color(0xFFFFD600)];
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Themes & Wallpaper', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 15),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: colors.map((c) => GestureDetector(
                onTap: () { widget.onSave(c, widget.dark, widget.wall); Navigator.pop(ctx); },
                child: CircleAvatar(backgroundColor: c, child: widget.accent.toARGB32() == c.toARGB32() ? const Icon(Icons.check, color: Colors.black) : null),
              )).toList(),
            ),
            SwitchListTile(
              title: const Text('Dark Mode'),
              value: widget.dark,
              activeThumbColor: widget.accent,
              onChanged: (v) { widget.onSave(widget.accent, v, widget.wall); Navigator.pop(ctx); },
            ),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: widget.accent, foregroundColor: Colors.black),
                    icon: const Icon(Icons.wallpaper),
                    label: const Text('Gallery Wallpaper'),
                    onPressed: () async {
                      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (f != null) widget.onSave(widget.accent, widget.dark, f.path);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                ),
                if (widget.wall != null)
                  IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () { widget.onSave(widget.accent, widget.dark, null); Navigator.pop(ctx); }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: widget.wall != null ? BoxDecoration(image: DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: 0.55), BlendMode.darken))) : null,
      child: Scaffold(
        backgroundColor: widget.wall != null ? Colors.transparent : null,
        appBar: AppBar(
          backgroundColor: widget.wall != null ? Colors.black54 : null,
          title: Row(children: [Icon(Icons.play_circle_fill, color: widget.accent), const SizedBox(width: 8), Text('PLAYit Pro', style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold))]),
          actions: [IconButton(icon: Icon(Icons.color_lens, color: widget.accent), onPressed: _themeMenu), IconButton(icon: const Icon(Icons.refresh), onPressed: _scan)],
        ),
        body: _loading ? Center(child: CircularProgressIndicator(color: widget.accent)) : _list(_tab == 0 ? _videos : _audios, _tab == 0),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _tab,
          selectedItemColor: widget.accent,
          onTap: (i) => setState(() => _tab = i),
          items: const [BottomNavigationBarItem(icon: Icon(Icons.video_library), label: 'Videos'), BottomNavigationBarItem(icon: Icon(Icons.music_note), label: 'MP3 Music')],
        ),
      ),
    );
  }

  Widget _list(List<AssetEntity> items, bool isVid) {
    if (items.isEmpty) return Center(child: Text(isVid ? 'Koi video nahi mila' : 'Koi MP3 song nahi mila'));
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (c, i) {
        final item = items[i];
        return ListTile(
          leading: CircleAvatar(backgroundColor: widget.accent.withValues(alpha: 0.2), child: Icon(isVid ? Icons.play_arrow : Icons.music_note, color: widget.accent)),
          title: Text(item.title ?? 'Unknown', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}'),
          onTap: () async {
            final f = await item.file;
            if (f != null && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => isVid ? VideoScreen(file: f, title: item.title ?? 'Video', accent: widget.accent) : AudioScreen(file: f, title: item.title ?? 'Audio', accent: widget.accent)));
          },
        );
      },
    );
  }
}

class VideoScreen extends StatefulWidget {
  final File file;
  final String title;
  final Color accent;
  const VideoScreen({super.key, required this.file, required this.title, required this.accent});
  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late VideoPlayerController _vc;
  ChewieController? _cc;
  @override
  void initState() { super.initState(); _init(); }
  Future<void> _init() async {
    _vc = VideoPlayerController.file(widget.file);
    await _vc.initialize();
    _cc = ChewieController(videoPlayerController: _vc, autoPlay: true, materialProgressColors: ChewieProgressColors(playedColor: widget.accent, handleColor: widget.accent));
    setState(() {});
  }
  @override
  void dispose() { _vc.dispose(); _cc?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: Colors.black, appBar: AppBar(title: Text(widget.title), backgroundColor: Colors.black), body: Center(child: _cc != null ? Chewie(controller: _cc!) : CircularProgressIndicator(color: widget.accent)));
  }
}

class AudioScreen extends StatefulWidget {
  final File file;
  final String title;
  final Color accent;
  const AudioScreen({super.key, required this.file, required this.title, required this.accent});
  @override
  State<AudioScreen> createState() => _AudioScreenState();
}

class _AudioScreenState extends State<AudioScreen> {
  final _ap = AudioPlayer();
  bool _play = false;
  @override
  void initState() { super.initState(); _ap.setFilePath(widget.file.path).then((_) { _ap.play(); setState(() => _play = true); }); }
  @override
  void dispose() { _ap.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Now Playing')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.album, size: 140, color: widget.accent),
            const SizedBox(height: 20),
                        Padding(padding: const EdgeInsets.all(16), child: Text(widget.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            IconButton(iconSize: 70, color: widget.accent, icon: Icon(_play ? Icons.pause_circle_filled : Icons.play_circle_filled), onPressed: () { _play ? _ap.pause() : _ap.play(); setState(() => _play = !_play); }),
          ],
        ),
      ),
    );
  }
}

