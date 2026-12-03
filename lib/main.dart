import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:media_kit/media_kit.dart' hide PlayerState;

import 'players.dart';
import 'me_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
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
  Map<String, String> _songArts = {};

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final arts = <String, String>{};
    for (final k in p.getKeys()) {
      if (k.startsWith('art_')) arts[k.substring(4)] = p.getString(k)!;
    }
    setState(() {
      _accent = Color(p.getInt('c') ?? 0xFF00E676);
      _wall = p.getString('w');
      _op = p.getDouble('op') ?? 0.55;
      _bl = p.getDouble('bl') ?? 0.0;
      _favs = (p.getStringList('favs') ?? []).toSet();
      _songArts = arts;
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

  Future<void> _pickSongArt(String id) async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (f == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final artDir = Directory('${dir.path}/song_arts');
    if (!await artDir.exists()) await artDir.create(recursive: true);
    final savedFile = await File(f.path).copy('${artDir.path}/art_$id.jpg');
    final p = await SharedPreferences.getInstance();
    await p.setString('art_$id', savedFile.path);
    setState(() => _songArts[id] = savedFile.path);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PLAYit Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(primaryColor: _accent, colorScheme: ColorScheme.dark(primary: _accent, secondary: _accent)),
      home: MainShell(accent: _accent, wall: _wall, op: _op, bl: _bl, favs: _favs, songArts: _songArts, onSaveTheme: _saveTheme, onToggleFav: _toggleFav, onPickArt: _pickSongArt),
    );
  }
}

class MainShell extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Set<String> favs;
  final Map<String, String> songArts;
  final Function(Color, String?, double, double) onSaveTheme;
  final Function(String) onToggleFav;
  final Function(String) onPickArt;
  const MainShell({super.key, required this.accent, required this.wall, required this.op, required this.bl, required this.favs, required this.songArts, required this.onSaveTheme, required this.onToggleFav, required this.onPickArt});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final PageController _pageCtrl = PageController();
  int _nav = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  List<AssetPathEntity> _vidFolders = [];
  List<AssetPathEntity> _audFolders = [];
  bool _loading = true;
  bool _isGrid = false;
  String _sortField = 'Name';
  bool _sortAsc = true;
  List<String> _vidPlaylists = ['Favorites'];
  List<String> _audPlaylists = ['Favorites'];

  @override
  void initState() { super.initState(); _loadPlaylists(); _scan(); }

  Future<void> _loadPlaylists() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _vidPlaylists = p.getStringList('v_pls') ?? ['Favorites'];
      _audPlaylists = p.getStringList('a_pls') ?? ['Favorites'];
    });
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
    _applySort();
    setState(() => _loading = false);
  }

  void _applySort() {
    int cmp(AssetEntity a, AssetEntity b) {
      int res = 0;
      if (_sortField == 'Date') {
        res = a.createDateTime.compareTo(b.createDateTime);
      } else if (_sortField == 'Size') {
        res = (a.width * a.height).compareTo(b.width * b.height);
      } else if (_sortField == 'Length') {
        res = a.duration.compareTo(b.duration);
      } else {
        res = (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase());
      }
      return _sortAsc ? res : -res;
    }
    _videos.sort(cmp);
    _audios.sort(cmp);
  }

  Future<void> _moveToRecycleBin(AssetEntity item, bool isVid) async {
    final f = await item.file;
    if (f == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final binDir = Directory('${dir.path}/.recycle_bin');
    if (!await binDir.exists()) await binDir.create(recursive: true);
    final name = f.path.split('/').last;
    final origDir = f.parent.path;
    final dest = '${binDir.path}/${DateTime.now().millisecondsSinceEpoch}_$name';
    await f.copy(dest);
    try {
      await PhotoManager.editor.deleteWithIds([item.id]);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    final binList = p.getStringList('recycle_bin') ?? [];
    binList.add('$dest|$origDir|$name|${isVid ? '1' : '0'}');
    await p.setStringList('recycle_bin', binList);
    await _scan();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Moved to Recycle Bin'), backgroundColor: widget.accent));
  }

  void _openSortDialog() {
    String tempField = _sortField;
    bool tempAsc = _sortAsc;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => AlertDialog(
          backgroundColor: const Color(0xFF222222),
          title: const Text('Sort by', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...['Date', 'Name', 'Size', 'Length'].map((f) => ListTile(
                dense: true,
                title: Text(f),
                trailing: Icon(tempField == f ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: tempField == f ? widget.accent : Colors.white54),
                onTap: () => setSt(() => tempField = f),
              )),
              const Divider(),
              ListTile(
                dense: true,
                title: Text(tempField == 'Name' ? 'From A to Z' : 'Ascending'),
                trailing: Icon(tempAsc ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: tempAsc ? widget.accent : Colors.white54),
                onTap: () => setSt(() => tempAsc = true),
              ),
              ListTile(
                dense: true,
                title: Text(tempField == 'Name' ? 'From Z to A' : 'Descending'),
                trailing: Icon(!tempAsc ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: !tempAsc ? widget.accent : Colors.white54),
                onTap: () => setSt(() => tempAsc = false),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Colors.white70))),
            TextButton(
              onPressed: () {
                setState(() { _sortField = tempField; _sortAsc = tempAsc; _applySort(); });
                Navigator.pop(ctx);
              },
              child: Text('OK', style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _withWallpaper(Widget child) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF121212), image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: widget.bl, sigmaY: widget.bl),
        child: Container(color: Colors.black.withValues(alpha: widget.wall != null ? widget.op : 0.0), child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _withWallpaper(
      Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
                    backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(_nav == 2 ? 'Me' : 'PLAYit', style: TextStyle(color: _nav == 2 ? Colors.white : widget.accent, fontSize: 22, fontWeight: FontWeight.bold)),
          actions: [
            if (_nav != 2) ...[
              IconButton(icon: const Icon(Icons.swap_vert), onPressed: _openSortDialog),
              IconButton(icon: Icon(_isGrid ? Icons.view_list : Icons.grid_view), onPressed: () => setState(() => _isGrid = !_isGrid)),
            ]
          ],
        ),
        body: _loading
            ? Center(child: CircularProgressIndicator(color: widget.accent))
            : Stack(
                children: [
                  PageView(
                    controller: _pageCtrl,
                    onPageChanged: (i) => setState(() => _nav = i),
                    children: [
                      _mediaTabs(true),
                      _mediaTabs(false),
                      MeTabScreen(accent: widget.accent, wall: widget.wall, op: widget.op, bl: widget.bl, onSaveTheme: widget.onSaveTheme, onRefresh: _scan),
                    ],
                  ),
                  Positioned(
                    bottom: 78, left: 16, right: 16,
                    child: ValueListenableBuilder<AssetEntity?>(
                      valueListenable: GlobalAudio.currentSong,
                      builder: (_, song, __) {
                        if (song == null) return const SizedBox.shrink();
                        return GestureDetector(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VinylAudioPlayer(accent: widget.accent, wall: widget.wall, opacity: widget.op, blur: widget.bl, favIds: widget.favs, songArts: widget.songArts, onToggleFav: widget.onToggleFav))),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0xFF1E1E1E), borderRadius: BorderRadius.circular(30), border: Border.all(color: widget.accent.withValues(alpha: 0.5))),
                            child: Row(
                              children: [
                                Icon(Icons.album, color: widget.accent),
                                const SizedBox(width: 10),
                                Expanded(child: Text(song.title ?? 'Playing', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                                StreamBuilder<PlayerState>(
                                  stream: GlobalAudio.player.playerStateStream,
                                  builder: (_, s) {
                                    final p = s.data?.playing ?? false;
                                    return IconButton(icon: Icon(p ? Icons.pause : Icons.play_arrow, color: widget.accent), onPressed: () => p ? GlobalAudio.player.pause() : GlobalAudio.player.play());
                                  },
                                ),
                                IconButton(icon: const Icon(Icons.skip_next), onPressed: GlobalAudio.next),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned(
                    bottom: 14, left: 0, right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xFF1F1F1F), borderRadius: BorderRadius.circular(35), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)]),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _pillItem(0, Icons.play_arrow_rounded, 'VIDEO'),
                            const SizedBox(width: 14),
                            _pillItem(1, Icons.music_note_rounded, 'MUSIC'),
                            const SizedBox(width: 14),
                            _pillItem(2, Icons.settings_rounded, 'ME'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _pillItem(int idx, IconData icon, String label) {
    final active = _nav == idx;
    return GestureDetector(
      onTap: () { setState(() => _nav = idx); _pageCtrl.animateToPage(idx, duration: const Duration(milliseconds: 250), curve: Curves.easeOut); },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: active ? widget.accent.withValues(alpha: 0.25) : Colors.transparent, borderRadius: BorderRadius.circular(25)),
        child: Row(children: [Icon(icon, color: active ? widget.accent : Colors.white70, size: 22), if (active) ...[const SizedBox(width: 6), Text(label, style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold, fontSize: 12))]]),
      ),
    );
  }

  Widget _mediaTabs(bool isVid) {
    final all = isVid ? _videos : _audios;
    final folders = isVid ? _vidFolders : _audFolders;
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicatorColor: widget.accent,
            labelColor: widget.accent,
            unselectedLabelColor: Colors.white70,
            labelStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            tabs: isVid ? const [Tab(text: 'Video'), Tab(text: 'Folder'), Tab(text: 'Playlist')] : const [Tab(text: 'All Songs'), Tab(text: 'Playlist'), Tab(text: 'Folder')],
          ),
          Expanded(
            child: TabBarView(
              children: isVid ? [_mediaView(all, true), _folderList(folders, true), _playlistManager(true)] : [_mediaView(all, false), _playlistManager(false), _folderList(folders, false)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playlistManager(bool isVid) {
    final list = isVid ? _vidPlaylists : _audPlaylists;
    final keyPrefix = isVid ? 'vpl_' : 'apl_';
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 130),
      children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: widget.accent, child: const Icon(Icons.add, color: Colors.black)),
          title: const Text('Create New Playlist', style: TextStyle(fontWeight: FontWeight.bold)),
          onTap: () {
            final tc = TextEditingController();
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: Colors.black,
                title: const Text('New Playlist Name'),
                content: TextField(controller: tc, decoration: const InputDecoration(hintText: 'Enter name')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  TextButton(
                    onPressed: () async {
                      final name = tc.text.trim();
                      if (name.isNotEmpty && !list.contains(name)) {
                        list.add(name);
                        final p = await SharedPreferences.getInstance();
                        await p.setStringList(isVid ? 'v_pls' : 'a_pls', list);
                        setState(() {});
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text('Create', style: TextStyle(color: widget.accent)),
                  ),
                ],
              ),
            );
          },
        ),
        const Divider(),
        ...list.asMap().entries.map((e) {
          final plName = e.value;
          return FutureBuilder<SharedPreferences>(
            future: SharedPreferences.getInstance(),
            builder: (_, snap) {
              final p = snap.data;
              final ids = plName == 'Favorites' ? widget.favs.toList() : (p?.getStringList('$keyPrefix$plName') ?? []);
              final coverPath = p?.getString('${keyPrefix}cover_$plName');
              final allItems = isVid ? _videos : _audios;
              final plItems = allItems.where((a) => ids.contains(a.id)).toList();

              return ListTile(
                leading: GestureDetector(
                  onTap: () async {
                    final img = await ImagePicker().pickImage(source: ImageSource.gallery);
                    if (img != null && p != null) {
                      final dir = await getApplicationDocumentsDirectory();
                      final saved = await File(img.path).copy('${dir.path}/pl_${DateTime.now().millisecondsSinceEpoch}.jpg');
                      await p.setString('${keyPrefix}cover_$plName', saved.path);
                      setState(() {});
                    }
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 52, height: 52,
                      color: widget.accent.withValues(alpha: 0.2),
                      child: coverPath != null && File(coverPath).existsSync()
                          ? Image.file(File(coverPath), fit: BoxFit.cover)
                          : Icon(plName == 'Favorites' ? Icons.star : Icons.playlist_play, color: widget.accent, size: 28),
                    ),
                  ),
                ),
                title: Text(plName, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('${plItems.length} items'),
                trailing: plName == 'Favorites'
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.edit, size: 20, color: Colors.white70),
                        onPressed: () {
                          final tc = TextEditingController(text: plName);
                          showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: Colors.black,
                              title: const Text('Rename Playlist'),
                              content: TextField(controller: tc),
                              actions: [
                                TextButton(
                                  onPressed: () async {
                                    list.removeAt(e.key);
                                    await p?.setStringList(isVid ? 'v_pls' : 'a_pls', list);
                                    setState(() {});
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  },
                                  child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    final newName = tc.text.trim();
                                    if (newName.isNotEmpty && p != null) {
                                      await p.setStringList('$keyPrefix$newName', ids);
                                      list[e.key] = newName;
                                      await p.setStringList(isVid ? 'v_pls' : 'a_pls', list);
                                      setState(() {});
                                    }
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  },
                                  child: Text('Save', style: TextStyle(color: widget.accent)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => _withWallpaper(
                    Scaffold(
                      backgroundColor: Colors.transparent,
                      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(plName)),
                      floatingActionButton: plName == 'Favorites'
                          ? null
                          : FloatingActionButton(
                              backgroundColor: widget.accent,
                              child: const Icon(Icons.add, color: Colors.black),
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  backgroundColor: Colors.black,
                                  builder: (mCtx) => ListView.builder(
                                    itemCount: allItems.length,
                                    itemBuilder: (_, idx) {
                                      final item = allItems[idx];
                                      return ListTile(
                                        title: Text(item.title ?? 'Media', maxLines: 1, overflow: TextOverflow.ellipsis),
                                        onTap: () async {
                                          if (p != null && !ids.contains(item.id)) {
                                            ids.add(item.id);
                                            await p.setStringList('$keyPrefix$plName', ids);
                                            setState(() {});
                                          }
                                          if (mCtx.mounted) Navigator.pop(mCtx);
                                        },
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                      body: _mediaView(plItems, isVid),
                    ),
                  )));
                },
              );
            },
          );
        }),
      ],
    );
  }

  Widget _folderList(List<AssetPathEntity> folders, bool isVid) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 130),
      itemCount: folders.length,
      itemBuilder: (_, i) => ListTile(
        leading: Icon(Icons.folder, color: widget.accent, size: 38),
        title: Text(folders[i].name, style: const TextStyle(fontWeight: FontWeight.w500)),
        onTap: () async {
          final items = await folders[i].getAssetListRange(start: 0, end: 300);
          if (mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => _withWallpaper(Scaffold(backgroundColor: Colors.transparent, appBar: AppBar(backgroundColor: Colors.transparent, title: Text(folders[i].name)), body: _mediaView(items, isVid)))));
          }
        },
      ),
    );
  }

  Widget _mediaView(List<AssetEntity> items, bool isVid) {
    if (items.isEmpty) return const Center(child: Text('No media files found'));
    if (_isGrid && isVid) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 130),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 1.15, crossAxisSpacing: 10, mainAxisSpacing: 10),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final item = items[i];
          final durText = '${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}';
          return InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(videos: items, initialIndex: i, accent: widget.accent, favIds: widget.favs, onToggleFav: widget.onToggleFav))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: FutureBuilder<Uint8List?>(
                          future: item.thumbnailDataWithSize(const ThumbnailSize(320, 180)),
                          builder: (_, snap) => snap.data != null ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true) : Container(color: Colors.white10, child: Icon(Icons.play_arrow, color: widget.accent)),
                        ),
                      ),
                      Positioned(bottom: 6, right: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)), child: Text(durText, style: const TextStyle(fontSize: 10, color: Colors.white)))),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                Text(item.title ?? 'Video', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ],
            ),
          );
        },
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 130),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        final folderName = item.relativePath?.split('/').where((e) => e.isNotEmpty).lastOrNull ?? 'Storage';
        final durText = '${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}';
        final artPath = widget.songArts[item.id];
        final hasArt = artPath != null && File(artPath).existsSync();
        return ListTile(
          leading: isVid
              ? SizedBox(
                  width: 105, height: 60,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: FutureBuilder<Uint8List?>(
                          future: item.thumbnailDataWithSize(const ThumbnailSize(240, 140)),
                          builder: (_, snap) => snap.data != null ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true) : Container(color: Colors.white10, child: Icon(Icons.play_arrow, color: widget.accent)),
                        ),
                      ),
                      Positioned(bottom: 4, right: 4, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)), child: Text(durText, style: const TextStyle(fontSize: 10, color: Colors.white)))),
                    ],
                  ),
                )
              : GestureDetector(
                  onTap: () => widget.onPickArt(item.id),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 48, height: 48,
                      color: widget.accent.withValues(alpha: 0.2),
                      child: hasArt ? Image.file(File(artPath), fit: BoxFit.cover, gaplessPlayback: true) : Icon(Icons.music_note, color: widget.accent),
                    ),
                  ),
                ),
          title: Text(item.title ?? 'Unknown', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
          subtitle: isVid
                        ? Row(children: [Icon(Icons.folder, size: 13, color: widget.accent), Flexible(child: Text(' $folderName', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.accent, fontSize: 12)))])
              : Text(durText, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                    trailing: IconButton(
            icon: const Icon(Icons.more_vert, size: 18, color: Colors.white54),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                backgroundColor: Colors.black,
                builder: (ctx) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: Icon(widget.favs.contains(item.id) ? Icons.star : Icons.star_border, color: widget.accent),
                      title: Text(widget.favs.contains(item.id) ? 'Remove from Favorites' : 'Add to Favorites'),
                      onTap: () { widget.onToggleFav(item.id); Navigator.pop(ctx); },
                    ),
                    ListTile(
                      leading: Icon(Icons.playlist_add, color: widget.accent),
                      title: const Text('Add to Playlist'),
                      onTap: () {
                        Navigator.pop(ctx);
                        final pls = (isVid ? _vidPlaylists : _audPlaylists).where((n) => n != 'Favorites').toList();
                        if (pls.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create a playlist first in Playlist tab')));
                          return;
                        }
                        showModalBottomSheet(
                          context: context,
                          backgroundColor: Colors.black,
                          builder: (pCtx) => ListView.builder(
                            shrinkWrap: true,
                            itemCount: pls.length,
                            itemBuilder: (_, idx) => ListTile(
                              leading: Icon(Icons.playlist_play, color: widget.accent),
                              title: Text(pls[idx]),
                              onTap: () async {
                                final p = await SharedPreferences.getInstance();
                                final key = '${isVid ? 'vpl_' : 'apl_'}${pls[idx]}';
                                final ids = p.getStringList(key) ?? [];
                                if (!ids.contains(item.id)) {
                                  ids.add(item.id);
                                  await p.setStringList(key, ids);
                                }
                                if (pCtx.mounted) Navigator.pop(pCtx);
                                if (mounted) {
                                  setState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${pls[idx]}'), backgroundColor: widget.accent));
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      title: const Text('Move to Recycle Bin'),
                      onTap: () { Navigator.pop(ctx); _moveToRecycleBin(item, isVid); },
                    ),
                  ],
                ),
              );
            },
          ),
          
          onTap: () async {
            if (isVid) {
              if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => SwipeVideoPlayer(videos: items, initialIndex: i, accent: widget.accent, favIds: widget.favs, onToggleFav: widget.onToggleFav)));
            } else {
              await GlobalAudio.playList(items, i);
              if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => VinylAudioPlayer(accent: widget.accent, wall: widget.wall, opacity: widget.op, blur: widget.bl, favIds: widget.favs, songArts: widget.songArts, onToggleFav: widget.onToggleFav)));
            }
          },
        );
      },
    );
  }
}
