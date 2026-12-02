import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'players.dart';
import 'me_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(androidNotificationChannelId: 'com.playit.pro.audio', androidNotificationChannelName: 'PLAYit Pro Audio', androidNotificationOngoing: true);
  runApp(const MyPlayitApp());
}

class MyPlayitApp extends StatefulWidget {
  const MyPlayitApp({super.key});
  @override
  State<MyPlayitApp> createState() => _MyPlayitAppState();
}

class _MyPlayitAppState extends State<MyPlayitApp> {
  Color _accent = const Color(0xFF00E676);
  String? _wall;
  double _op = 0.55;
  double _bl = 0.0;
  Set<String> _favs = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _accent = Color(p.getInt('c') ?? 0xFF00E676);
      _wall = p.getString('w');
      _op = p.getDouble('op') ?? 0.55;
      _bl = p.getDouble('bl') ?? 0.0;
      _favs = (p.getStringList('favs') ?? []).toSet();
    });
  }

  Future<void> _saveTheme(Color c, String? w, double op, double bl) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('c', c.toARGB32());
    await p.setDouble('op', op);
    await p.setDouble('bl', bl);
    w != null ? await p.setString('w', w) : await p.remove('w');
    setState(() { _accent = c; _wall = w; _op = op; _bl = bl; });
  }

  Future<void> _toggleFav(String id) async {
    final p = await SharedPreferences.getInstance();
    _favs.contains(id) ? _favs.remove(id) : _favs.add(id);
    await p.setStringList('favs', _favs.toList());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PLAYit Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(primaryColor: _accent, colorScheme: ColorScheme.dark(primary: _accent, secondary: _accent)),
      home: MainShell(accent: _accent, wall: _wall, op: _op, bl: _bl, favs: _favs, onSaveTheme: _saveTheme, onToggleFav: _toggleFav),
    );
  }
}

class MainShell extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Set<String> favs;
  final Function(Color, String?, double, double) onSaveTheme;
  final Function(String) onToggleFav;
  const MainShell({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.favs, required this.onSaveTheme, required this.onToggleFav});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _nav = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  List<AssetPathEntity> _vidFolders = [];
  List<AssetPathEntity> _audFolders = [];
  bool _loading = true;
  bool _isGrid = false;
  bool _sortAsc = false;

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
      _vidFolders = await PhotoManager.getAssetPathList(type: RequestType.video);
      if (_vidFolders.isNotEmpty) _videos = await _vidFolders.first.getAssetListRange(start: 0, end: 500);
      _audFolders = await PhotoManager.getAssetPathList(type: RequestType.audio);
      if (_audFolders.isNotEmpty) _audios = await _audFolders.first.getAssetListRange(start: 0, end: 500);
    }
    setState(() => _loading = false);
  }

  void _toggleSort() {
    setState(() {
      _sortAsc = !_sortAsc;
      _videos.sort((a, b) => _sortAsc ? (a.title ?? '').compareTo(b.title ?? '') : (b.title ?? '').compareTo(a.title ?? ''));
      _audios.sort((a, b) => _sortAsc ? (a.title ?? '').compareTo(b.title ?? '') : (b.title ?? '').compareTo(a.title ?? ''));
    });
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
            elevation: 0,
            title: Text(_nav == 2 ? 'Me' : 'PLAYit', style: TextStyle(color: _nav == 2 ? Colors.white : widget.accent, fontSize: 22, fontWeight: FontWeight.bold)),
            actions: [
              if (_nav != 2) ...[
                IconButton(icon: const Icon(Icons.swap_vert), tooltip: 'Sort', onPressed: _toggleSort),
                IconButton(icon: Icon(_isGrid ? Icons.view_list : Icons.grid_view), tooltip: 'Grid/List', onPressed: () => setState(() => _isGrid = !_isGrid)),
              ]
            ],
          ),
          body: _loading
              ? Center(child: CircularProgressIndicator(color: widget.accent))
              : _nav == 0
                  ? _mediaTabs(true)
                  : _nav == 1
                      ? _mediaTabs(false)
                      : MeTabScreen(accent: widget.accent, wall: widget.wall, op: widget.op, bl: widget.bl, onSaveTheme: widget.onSaveTheme, onRefresh: _scan),
          bottomNavigationBar: BottomNavigationBar(
            currentIndex: _nav,
            selectedItemColor: widget.accent,
            unselectedItemColor: Colors.white60,
            backgroundColor: Colors.black87,
            onTap: (i) => setState(() => _nav = i),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.play_arrow), label: 'VIDEO'),
              BottomNavigationBarItem(icon: Icon(Icons.music_note), label: 'MUSIC'),
              BottomNavigationBarItem(icon: Icon(Icons.person), label: 'ME'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mediaTabs(bool isVid) {
    final all = isVid ? _videos : _audios;
    final favs = all.where((e) => widget.favs.contains(e.id)).toList();
    final folders = isVid ? _vidFolders : _audFolders;
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            indicatorColor: widget.accent,
            labelColor: widget.accent,
            unselectedLabelColor: Colors.white70,
            tabs: isVid ? const [Tab(text: 'Video'), Tab(text: 'Folder'), Tab(text: 'Playlist')] : const [Tab(text: 'All Songs'), Tab(text: 'Playlist'), Tab(text: 'Folder')],
          ),
          Expanded(
            child: TabBarView(
              children: isVid
                  ? [_mediaView(all, true), _folderList(folders, true), _mediaView(favs, true)]
                  : [_mediaView(all, false), _mediaView(favs, false), _folderList(folders, false)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _folderList(List<AssetPathEntity> folders, bool isVid) {
    return ListView.builder(
      itemCount: folders.length,
      itemBuilder: (_, i) => ListTile(
        leading: Icon(Icons.folder, color: widget.accent, size: 38),
        title: Text(folders[i].name, style: const TextStyle(fontWeight: FontWeight.w500)),
        onTap: () async {
          final items = await folders[i].getAssetListRange(start: 0, end: 300);
          if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(folders[i].name)), body: _mediaView(items, isVid))));
        },
      ),
    );
  }

  Widget _mediaView(List<AssetEntity> items, bool isVid) {
    if (items.isEmpty) return const Center(child: Text('Koi file nahi mili'));
    if (_isGrid && isVid) {
      return GridView.builder(
        padding: const EdgeInsets.all(10),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 1.15, crossAxisSpacing: 10, mainAxisSpacing: 10),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final item = items[i];
          return InkWell(
            onTap: () async {
              final f = await item.file;
              if (f != null && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: f, title: item.title ?? 'Video', accent: widget.accent)));
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Container(decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(10)), child: Center(child: Icon(Icons.play_circle_fill, color: widget.accent, size: 42)))),
                const SizedBox(height: 5),
                Text(item.title ?? 'Video', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                Text('📁 ${item.relativePath?.split('/').where((e) => e.isNotEmpty).lastOrNull ?? 'Storage'}', style: TextStyle(fontSize: 11, color: widget.accent)),
              ],
            ),
          );
        },
      );
    }

    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        final isFav = widget.favs.contains(item.id);
        final folderName = item.relativePath?.split('/').where((e) => e.isNotEmpty).lastOrNull ?? 'Storage';
        return ListTile(
          leading: Container(
            width: isVid ? 80 : 48,
            height: 48,
                        decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
            child: Icon(isVid ? Icons.play_arrow : Icons.music_note, color: widget.accent),
          ),
          title: Text(item.title ?? 'Unknown', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Row(
            children: [
              Text('${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}  '),
              if (isVid) Icon(Icons.folder, size: 13, color: widget.accent),
              if (isVid) Flexible(child: Text(' $folderName', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.accent, fontSize: 12))),
            ],
          ),
          trailing: IconButton(icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? widget.accent : Colors.white54), onPressed: () => widget.onToggleFav(item.id)),
          onTap: () async {
            if (isVid) {
              final f = await item.file;
              if (f != null && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(file: f, title: item.title ?? 'Video', accent: widget.accent)));
            } else {
              if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => VinylAudioPlayer(songs: items, index: i, accent: widget.accent, wall: widget.wall, opacity: widget.op, blur: widget.bl, favIds: widget.favs, onToggleFav: widget.onToggleFav)));
            }
          },
        );
      },
    );
  }
}

