import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.playit.pro.audio',
    androidNotificationChannelName: 'PLAYit Pro Audio',
    androidNotificationOngoing: true,
  );
  runApp(const MyPlayitApp());
}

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
    await [Permission.videos, Permission.audio, Permission.storage, Permission.notification].request();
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
            if (isVid) {
              final f = await item.file;
              if (f != null && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => VideoScreen(file: f, title: item.title ?? 'Video', accent: widget.accent)));
            } else {
              if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => AudioScreen(songs: _audios, index: i, accent: widget.accent, wall: widget.wall, onWallChange: (w) => widget.onSave(widget.accent, widget.dark, w))));
            }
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
  final List<AssetEntity> songs;
  final int index;
  final Color accent;
  final String? wall;
  final Function(String?) onWallChange;
  const AudioScreen({super.key, required this.songs, required this.index, required this.accent, required this.wall, required this.onWallChange});
  @override
  State<AudioScreen> createState() => _AudioScreenState();
}

class _AudioScreenState extends State<AudioScreen> with SingleTickerProviderStateMixin {
  final _ap = AudioPlayer();
  late int _idx;
    late String? _currWall;
  bool _loop = false;
  late AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _idx = widget.index;
    _currWall = widget.wall;
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
    _playSong(_idx);
    _ap.playerStateStream.listen((s) {
      if (mounted) s.playing ? _spin.repeat() : _spin.stop();
      if (s.processingState == ProcessingState.completed) _next();
    });
  }

  Future<void> _playSong(int i) async {
    final f = await widget.songs[i].file;
    if (f == null) return;
    setState(() => _idx = i);
    await _ap.setAudioSource(AudioSource.file(f.path, tag: MediaItem(id: '$i', title: widget.songs[i].title ?? 'Music', artist: 'PLAYit Pro')));
    _ap.play();
  }

  void _next() { _playSong((_idx + 1) % widget.songs.length); }
  void _prev() { _playSong((_idx - 1 + widget.songs.length) % widget.songs.length); }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() { _spin.dispose(); _ap.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final title = widget.songs[_idx].title ?? 'Unknown';
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141810),
        image: _currWall != null ? DecorationImage(image: FileImage(File(_currWall!)), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: 0.6), BlendMode.darken)) : null,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          title: Column(children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Text('<unknown>', style: TextStyle(fontSize: 12, color: Colors.white60)),
          ]),
        ),
        body: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            RotationTransition(
              turns: _spin,
              child: Container(
                width: 230, height: 230,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF1A1A1A),
                  border: Border.all(color: widget.accent.withValues(alpha: 0.6), width: 3),
                  boxShadow: [BoxShadow(color: widget.accent.withValues(alpha: 0.25), blurRadius: 25, spreadRadius: 5)],
                ),
                child: Center(
                  child: Container(
                    width: 85, height: 85,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [widget.accent, Colors.blueAccent, Colors.purpleAccent, widget.accent])),
                    child: const Center(child: CircleAvatar(radius: 10, backgroundColor: Colors.black)),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(icon: const Icon(Icons.star_border, color: Colors.white70), onPressed: () {}),
                IconButton(
                  icon: Icon(Icons.checkroom, color: widget.accent),
                  tooltip: 'Change Wallpaper',
                  onPressed: () async {
                    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
                    if (f != null) { setState(() => _currWall = f.path); widget.onWallChange(f.path); }
                  },
                ),
                if (_currWall != null)
                  IconButton(icon: const Icon(Icons.wallpaper, color: Colors.redAccent), onPressed: () { setState(() => _currWall = null); widget.onWallChange(null); }),
              ],
            ),
            StreamBuilder<Duration>(
              stream: _ap.positionStream,
              builder: (ctx, snap) {
                final pos = snap.data ?? Duration.zero;
                final dur = _ap.duration ?? const Duration(seconds: 1);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(children: [
                    Slider(
                      activeColor: Colors.white,
                      inactiveColor: Colors.white24,
                      value: pos.inSeconds.toDouble().clamp(0, dur.inSeconds.toDouble()),
                      max: dur.inSeconds.toDouble() > 0 ? dur.inSeconds.toDouble() : 1,
                      onChanged: (v) => _ap.seek(Duration(seconds: v.toInt())),
                    ),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(_fmt(pos), style: const TextStyle(fontSize: 12)), Text(_fmt(dur), style: const TextStyle(fontSize: 12))]),
                  ]),
                );
              },
            ),
            StreamBuilder<PlayerState>(
              stream: _ap.playerStateStream,
              builder: (ctx, snap) {
                final playing = snap.data?.playing ?? false;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      icon: Icon(_loop ? Icons.repeat_one : Icons.repeat, color: _loop ? widget.accent : Colors.white70),
                      onPressed: () { setState(() => _loop = !_loop); _ap.setLoopMode(_loop ? LoopMode.one : LoopMode.off); },
                    ),
                    IconButton(icon: const Icon(Icons.skip_previous, size: 36), onPressed: _prev),
                    GestureDetector(
                      onTap: () => playing ? _ap.pause() : _ap.play(),
                      child: CircleAvatar(radius: 32, backgroundColor: Colors.white, child: Icon(playing ? Icons.pause : Icons.play_arrow, color: Colors.black, size: 36)),
                    ),
                    IconButton(icon: const Icon(Icons.skip_next, size: 36), onPressed: _next),
                    IconButton(icon: const Icon(Icons.queue_music, color: Colors.white70), onPressed: () => Navigator.pop(context)),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

