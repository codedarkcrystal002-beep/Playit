import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'players.dart';
import 'me_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.playit.pro.audio',
    androidNotificationChannelName: 'PLAYit Pro Audio',
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,
    notificationColor: const Color(0xFFFF4D6D),
  );
  runApp(const PlayitApp());
}

class PlayitApp extends StatefulWidget {
  const PlayitApp({super.key});
  @override
  State<PlayitApp> createState() => _PlayitAppState();
}

class _PlayitAppState extends State<PlayitApp> {
  Color _accent = const Color(0xFF00E676);
  String? _wallpaper;
  double _opacity = 0.55;
  double _blur = 0.0;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _accent = Color(p.getInt('accent') ?? 0xFF00E676);
      final wp = p.getString('wall');
      _wallpaper = (wp != null && File(wp).existsSync()) ? wp : null;
      _opacity = p.getDouble('opacity') ?? 0.55;
      _blur = p.getDouble('blur') ?? 0.0;
    });
    GlobalAudio.wallPath = _wallpaper;
  }

  Future<void> _saveTheme(Color c, String? w, double op, double bl) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('accent', c.toARGB32());
    if (w != null) {
      await p.setString('wall', w);
    } else {
      await p.remove('wall');
    }
    await p.setDouble('opacity', op);
    await p.setDouble('blur', bl);
    GlobalAudio.wallPath = w;
    setState(() {
      _accent = c;
      _wallpaper = w;
      _opacity = op;
      _blur = bl;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: ColorScheme.dark(primary: _accent),
      ),
      home: HomeShell(
        accent: _accent,
        wallpaper: _wallpaper,
        opacity: _opacity,
        blur: _blur,
        onSaveTheme: _saveTheme,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final Color accent;
  final String? wallpaper;
  final double opacity;
  final double blur;
  final Function(Color, String?, double, double) onSaveTheme;

  const HomeShell({
    super.key,
    required this.accent,
    required this.wallpaper,
    required this.opacity,
    required this.blur,
    required this.onSaveTheme,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _navIndex = 0;
  int _videoSubTab = 0;
  int _musicSubTab = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  List<AssetPathEntity> _vidFolders = [];
  List<AssetPathEntity> _audFolders = [];
  Set<String> _hiddenIds = {};
  Set<String> _favIds = {};
  Map<String, String> _songArts = {};
  int _sortBy = 0;
  bool _sortAsc = true;
  bool _loading = true;
  bool _permDenied = false;

  @override
  void initState() {
    super.initState();
    GlobalAudio.initListener();
    _initScan();
  }

  Future<void> _initScan() async {
    setState(() => _loading = true);
    final p = await SharedPreferences.getInstance();
    _hiddenIds = (p.getStringList('hidden_ids') ?? []).toSet();
    _favIds = (p.getStringList('fav_ids') ?? []).toSet();
    final artKeys = p.getStringList('art_keys') ?? [];
    for (final k in artKeys) {
      final path = p.getString('art_$k');
      if (path != null && File(path).existsSync()) _songArts[k] = path;
    }

    if (Platform.isAndroid) {
      final info = await DeviceInfoPlugin().androidInfo;
      if (info.version.sdkInt >= 33) {
        await [Permission.videos, Permission.audio, Permission.photos].request();
      } else {
        await Permission.storage.request();
      }
      if (!await Permission.manageExternalStorage.isGranted) {
        await Permission.manageExternalStorage.request();
      }
    }

    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth && !ps.hasAccess) {
      setState(() {
        _permDenied = true;
        _loading = false;
      });
      return;
    }

    final vPaths = await PhotoManager.getAssetPathList(type: RequestType.video);
    final aPaths = await PhotoManager.getAssetPathList(type: RequestType.audio);
    final vAll = await PhotoManager.getAssetPathList(type: RequestType.video, hasAll: true);
    final aAll = await PhotoManager.getAssetPathList(type: RequestType.audio, hasAll: true);

    List<AssetEntity> vids = [];
    List<AssetEntity> auds = [];
    if (vAll.isNotEmpty) {
      final total = await vAll.first.assetCountAsync;
      if (total > 0) vids = await vAll.first.getAssetListRange(start: 0, end: total);
    }
    if (aAll.isNotEmpty) {
      final total = await aAll.first.assetCountAsync;
      if (total > 0) auds = await aAll.first.getAssetListRange(start: 0, end: total);
    }

    vids = vids.where((e) => !_hiddenIds.contains(e.id)).toList();
    auds = auds.where((e) => !_hiddenIds.contains(e.id)).toList();

    setState(() {
      _videos = vids;
      _audios = auds;
      _vidFolders = vPaths.where((f) => !f.isAll).toList();
      _audFolders = aPaths.where((f) => !f.isAll).toList();
      _permDenied = false;
      _loading = false;
    });
    _applySort();
  }

  void _applySort() {
    int cmp(AssetEntity a, AssetEntity b) {
      int res = 0;
      if (_sortBy == 0) {
        res = b.createDateTime.compareTo(a.createDateTime);
      } else if (_sortBy == 1) {
        res = (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase());
      } else if (_sortBy == 2) {
        res = a.duration.compareTo(b.duration);
      } else {
        res = (a.size.width * a.size.height).compareTo(b.size.width * b.size.height);
      }
      return _sortAsc ? res : -res;
    }

    setState(() {
      _videos.sort(cmp);
      _audios.sort(cmp);
      _vidFolders.sort((a, b) => _sortAsc
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : b.name.toLowerCase().compareTo(a.name.toLowerCase()));
      _audFolders.sort((a, b) => _sortAsc
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : b.name.toLowerCase().compareTo(a.name.toLowerCase()));
    });
  }

  Future<void> _toggleFav(String id) async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      if (_favIds.contains(id)) {
        _favIds.remove(id);
      } else {
        _favIds.add(id);
      }
    });
    await p.setStringList('fav_ids', _favIds.toList());
  }

  Future<void> _moveToRecycleBin(AssetEntity item, bool isVid) async {
    final f = await item.file;
    if (f == null) return;
    final p = await SharedPreferences.getInstance();
    final bin = p.getStringList('recycle_bin') ?? [];
    bin.add('${item.id}|${item.title ?? 'File'}|${f.path}|${isVid ? 'v' : 'a'}|${DateTime.now().millisecondsSinceEpoch}');
    await p.setStringList('recycle_bin', bin);
    _hiddenIds.add(item.id);
    await p.setStringList('hidden_ids', _hiddenIds.toList());
    setState(() {
      _videos.removeWhere((e) => e.id == item.id);
      _audios.removeWhere((e) => e.id == item.id);
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: const Text('Moved to Recycle Bin'), backgroundColor: widget.accent),
      );
    }
  }

  void _openSortSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sort by', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _sortIcon(Icons.calendar_today, 'Date', 0, setSt),
                  _sortIcon(Icons.sort_by_alpha, 'Name', 1, setSt),
                  _sortIcon(Icons.timer, 'Length', 2, setSt),
                  _sortIcon(Icons.sd_storage, 'Size', 3, setSt),
                ],
              ),
              const Divider(height: 24, color: Colors.white24),
              if (_sortBy == 0) ...[
                _sortTile('Newest', true, () {
                  setState(() => _sortAsc = true);
                  _applySort();
                  Navigator.pop(ctx);
                }),
                _sortTile('Oldest', false, () {
                  setState(() => _sortAsc = false);
                  _applySort();
                  Navigator.pop(ctx);
                }),
              ] else ...[
                _sortTile('Ascending', true, () {
                  setState(() => _sortAsc = true);
                  _applySort();
                  Navigator.pop(ctx);
                }),
                _sortTile('Descending', false, () {
                  setState(() => _sortAsc = false);
                  _applySort();
                                    Navigator.pop(ctx);
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sortIcon(IconData icon, String label, int idx, StateSetter setSt) {
    final sel = _sortBy == idx;
    return GestureDetector(
      onTap: () => setSt(() => _sortBy = idx),
      child: Column(
        children: [
          CircleAvatar(
            backgroundColor: sel ? widget.accent : Colors.white12,
            child: Icon(icon, color: sel ? Colors.black : Colors.white),
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _sortTile(String label, bool asc, VoidCallback onTap) {
    final sel = _sortAsc == asc;
    return ListTile(
      title: Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white)),
      trailing: sel ? Icon(Icons.check, color: widget.accent) : null,
      onTap: onTap,
    );
  }

  void _openSearch() {
    final list = _navIndex == 0 ? _videos : _audios;
    showSearch(
      context: context,
      delegate: MediaSearchDelegate(
        items: list,
        isVid: _navIndex == 0,
        accent: widget.accent,
        wall: widget.wallpaper,
        op: widget.opacity,
        bl: widget.blur,
        favIds: _favIds,
        songArts: _songArts,
        onToggleFav: _toggleFav,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool showSortBtn = (_navIndex == 0 && (_videoSubTab == 0 || _videoSubTab == 1)) ||
        (_navIndex == 1 && (_musicSubTab == 0 || _musicSubTab == 1));

    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.wallpaper != null)
          Image.file(File(widget.wallpaper!), fit: BoxFit.cover)
        else
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF141810), Color(0xFF0A0C08)],
              ),
            ),
          ),
        BackdropFilter(
          filter: ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
          child: Container(
            color: Colors.black.withValues(alpha: widget.wallpaper != null ? widget.opacity : 0.0),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              _navIndex == 0 ? 'PLAYit' : (_navIndex == 1 ? 'Music' : 'Me'),
              style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold, fontSize: 22),
            ),
            actions: [
              if (_navIndex != 2)
                IconButton(icon: const Icon(Icons.search, color: Colors.white), onPressed: _openSearch),
              if (showSortBtn)
                IconButton(icon: const Icon(Icons.swap_vert, color: Colors.white), onPressed: _openSortSheet),
            ],
          ),
          body: _permDenied
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Storage Permission Required to Load Videos & Music', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: widget.accent),
                        onPressed: () async {
                          await openAppSettings();
                          _initScan();
                        },
                        child: const Text('Grant Permission', style: TextStyle(color: Colors.black)),
                      ),
                    ],
                  ),
                )
              : _loading
                  ? Center(child: CircularProgressIndicator(color: widget.accent))
                  : _buildBody(),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildMiniAudioBar(),
              BottomNavigationBar(
                backgroundColor: Colors.black.withValues(alpha: 0.78),
                selectedItemColor: widget.accent,
                unselectedItemColor: Colors.white60,
                currentIndex: _navIndex,
                onTap: (i) => setState(() => _navIndex = i),
                items: const [
                  BottomNavigationBarItem(icon: Icon(Icons.video_library_rounded), label: 'Video'),
                  BottomNavigationBarItem(icon: Icon(Icons.music_note_rounded), label: 'Music'),
                  BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Me'),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_navIndex == 2) {
      return MeTabScreen(
        accent: widget.accent,
        wall: widget.wallpaper,
        op: widget.opacity,
        bl: widget.blur,
        onSaveTheme: widget.onSaveTheme,
        onRefresh: _initScan,
      );
    }
    final isVid = _navIndex == 0;
    final sub = isVid ? _videoSubTab : _musicSubTab;
    return Column(
      children: [
        Row(
          children: [
            _subTabBtn(isVid ? 'Video' : 'All Songs', 0, sub, (v) => setState(() => isVid ? _videoSubTab = v : _musicSubTab = v)),
            _subTabBtn('Folder', 1, sub, (v) => setState(() => isVid ? _videoSubTab = v : _musicSubTab = v)),
            _subTabBtn('Playlist', 2, sub, (v) => setState(() => isVid ? _videoSubTab = v : _musicSubTab = v)),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: sub == 0
              ? _buildMediaList(isVid ? _videos : _audios, isVid)
              : (sub == 1
                  ? _buildFolderList(isVid ? _vidFolders : _audFolders, isVid)
                  : PlaylistTabView(
                      isVid: isVid,
                      allItems: isVid ? _videos : _audios,
                      favIds: _favIds,
                      accent: widget.accent,
                      wall: widget.wallpaper,
                      op: widget.opacity,
                      bl: widget.blur,
                      songArts: _songArts,
                      onToggleFav: _toggleFav,
                    )),
        ),
      ],
    );
  }

  Widget _subTabBtn(String label, int idx, int curr, Function(int) onTap) {
    final sel = idx == curr;
    return GestureDetector(
      onTap: () => onTap(idx),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                color: sel ? widget.accent : Colors.white70,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 4),
            Container(height: 3, width: 24, color: sel ? widget.accent : Colors.transparent),
          ],
        ),
      ),
    );
  }

  Widget _buildFolderList(List<AssetPathEntity> folders, bool isVid) {
    if (folders.isEmpty) return const Center(child: Text('No folders found', style: TextStyle(color: Colors.white54)));
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: folders.length,
      itemBuilder: (_, i) {
        final f = folders[i];
        return FutureBuilder<int>(
          future: f.assetCountAsync,
          builder: (_, snap) => ListTile(
            leading: Icon(Icons.folder_rounded, color: widget.accent, size: 42),
            title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w500)),
            subtitle: Text('${snap.data ?? 0} ${isVid ? 'videos' : 'songs'}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => FolderItemsScreen(
                  folder: f,
                  isVid: isVid,
                  hiddenIds: _hiddenIds,
                  favIds: _favIds,
                  accent: widget.accent,
                  wall: widget.wallpaper,
                  op: widget.opacity,
                  bl: widget.blur,
                  songArts: _songArts,
                  onToggleFav: _toggleFav,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMediaList(List<AssetEntity> items, bool isVid) {
    if (items.isEmpty) return Center(child: Text(isVid ? 'No videos found' : 'No songs found', style: const TextStyle(color: Colors.white54)));
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        final dur = '${(item.duration / 60).floor().toString().padLeft(2, '0')}:${(item.duration % 60).toString().padLeft(2, '0')}';

        return ValueListenableBuilder<AssetEntity?>(
          valueListenable: GlobalAudio.currentSong,
          builder: (_, playingSong, __) {
            final bool isPlayingThisSong = !isVid && playingSong?.id == item.id;
            return ListTile(
              leading: isVid
                  ? SizedBox(
                      width: 112,
                      height: 64,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: AssetThumbWidget(asset: item, width: 220, height: 130),
                          ),
                          Positioned(
                            bottom: 4,
                            right: 4,
                                                        child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
                              child: Text(dur, style: const TextStyle(fontSize: 10, color: Colors.white)),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isPlayingThisSong ? widget.accent.withValues(alpha: 0.25) : widget.accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: isPlayingThisSong
                          ? Center(child: _MiniPlayingBars(color: widget.accent))
                          : Icon(Icons.music_note, color: widget.accent),
                    ),
              title: Text(
                item.title ?? 'Unknown',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: isPlayingThisSong ? FontWeight.bold : FontWeight.w500,
                  color: isPlayingThisSong ? widget.accent : Colors.white,
                ),
              ),
              subtitle: Text(
                isVid ? '${item.width}x${item.height}' : dur,
                style: TextStyle(fontSize: 11, color: isPlayingThisSong ? widget.accent.withValues(alpha: 0.8) : Colors.white54),
              ),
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
                          leading: Icon(_favIds.contains(item.id) ? Icons.star : Icons.star_border, color: widget.accent),
                          title: Text(_favIds.contains(item.id) ? 'Remove from Favorites' : 'Add to Favorites'),
                          onTap: () {
                            _toggleFav(item.id);
                            Navigator.pop(ctx);
                          },
                        ),
                        ListTile(
                          leading: Icon(Icons.playlist_add, color: widget.accent),
                          title: const Text('Add to Playlist'),
                          onTap: () async {
                            Navigator.pop(ctx);
                            final p = await SharedPreferences.getInstance();
                            final pls = (p.getStringList(isVid ? 'vid_playlists' : 'aud_playlists') ?? ['Favorites'])
                                .where((n) => n != 'Favorites')
                                .toList();
                            if (pls.isEmpty) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create a playlist first in Playlist tab')));
                              }
                              return;
                            }
                            if (!mounted) return;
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
                          onTap: () {
                            Navigator.pop(ctx);
                            _moveToRecycleBin(item, isVid);
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              onTap: () async {
                if (isVid) {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SwipeVideoPlayer(
                        videos: items,
                        initialIndex: i,
                        accent: widget.accent,
                        favIds: _favIds,
                        onToggleFav: _toggleFav,
                      ),
                    ),
                  );
                } else {
                  await GlobalAudio.playList(items, i);
                  if (mounted) {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => VinylAudioPlayer(
                          accent: widget.accent,
                          wall: widget.wallpaper,
                          opacity: widget.opacity,
                          blur: widget.blur,
                          favIds: _favIds,
                          songArts: _songArts,
                          onToggleFav: _toggleFav,
                        ),
                      ),
                    );
                  }
                }
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMiniAudioBar() {
    return ValueListenableBuilder<AssetEntity?>(
      valueListenable: GlobalAudio.currentSong,
      builder: (_, song, __) {
        if (song == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => VinylAudioPlayer(
                accent: widget.accent,
                wall: widget.wallpaper,
                opacity: widget.opacity,
                blur: widget.blur,
                favIds: _favIds,
                songArts: _songArts,
                onToggleFav: _toggleFav,
              ),
            ),
          ),
          child: Container(
            height: 58,
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: widget.accent.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                _MiniPlayingBars(color: widget.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    song.title ?? 'Music',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: widget.accent),
                  ),
                ),
                StreamBuilder<ja.PlayerState>(
                  stream: GlobalAudio.player.playerStateStream,
                  builder: (_, snap) {
                    final playing = snap.data?.playing ?? false;
                    return IconButton(
                      icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, color: widget.accent, size: 32),
                      onPressed: () => playing ? GlobalAudio.player.pause() : GlobalAudio.player.play(),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                  tooltip: 'Stop & Close',
                  onPressed: GlobalAudio.stopAndClose,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniPlayingBars extends StatefulWidget {
  final Color color;
  const _MiniPlayingBars({required this.color});
  @override
  State<_MiniPlayingBars> createState() => _MiniPlayingBarsState();
}

class _MiniPlayingBarsState extends State<_MiniPlayingBars> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 550))..repeat(reverse: true);
  }

  @override
  void dispose() {
        _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ja.PlayerState>(
      stream: GlobalAudio.player.playerStateStream,
      builder: (_, snap) {
        final playing = snap.data?.playing ?? GlobalAudio.player.playing;
        return AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final t = playing ? _ctrl.value : 0.15;
            final h1 = 5.0 + 13.0 * sin(t * pi).abs();
            final h2 = 5.0 + 15.0 * cos(t * pi * 0.85).abs();
            final h3 = 5.0 + 12.0 * sin(t * pi + 1.1).abs();
            final h4 = 5.0 + 14.0 * cos(t * pi + 0.6).abs();
            return SizedBox(
              width: 22,
              height: 22,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [h1, h2, h3, h4]
                    .map((h) => Container(
                          width: 3,
                          height: h,
                          decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
                        ))
                    .toList(),
              ),
            );
          },
        );
      },
    );
  }
}

class AssetThumbWidget extends StatelessWidget {
  final AssetEntity asset;
  final int width;
  final int height;
  const AssetThumbWidget({super.key, required this.asset, required this.width, required this.height});
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(ThumbnailSize(width, height)),
      builder: (_, snap) {
        if (snap.data != null) return Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true);
        return Container(color: Colors.white10, child: const Icon(Icons.video_file, color: Colors.white30));
      },
    );
  }
}

class FolderItemsScreen extends StatefulWidget {
  final AssetPathEntity folder;
  final bool isVid;
  final Set<String> hiddenIds;
  final Set<String> favIds;
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Map<String, String> songArts;
  final Function(String) onToggleFav;

  const FolderItemsScreen({
    super.key,
    required this.folder,
    required this.isVid,
    required this.hiddenIds,
    required this.favIds,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.songArts,
    required this.onToggleFav,
  });

  @override
  State<FolderItemsScreen> createState() => _FolderItemsScreenState();
}

class _FolderItemsScreenState extends State<FolderItemsScreen> {
  List<AssetEntity> _list = [];
  int _sortBy = 0;
  bool _sortAsc = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await widget.folder.assetCountAsync;
    if (c > 0) {
      final raw = await widget.folder.getAssetListRange(start: 0, end: c);
      setState(() => _list = raw.where((e) => !widget.hiddenIds.contains(e.id)).toList());
      _applySort();
    }
  }

  void _applySort() {
    int cmp(AssetEntity a, AssetEntity b) {
      int res = 0;
      if (_sortBy == 0) {
        res = b.createDateTime.compareTo(a.createDateTime);
      } else if (_sortBy == 1) {
        res = (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase());
      } else if (_sortBy == 2) {
        res = a.duration.compareTo(b.duration);
      } else {
        res = (a.size.width * a.size.height).compareTo(b.size.width * b.size.height);
      }
      return _sortAsc ? res : -res;
    }

    setState(() => _list.sort(cmp));
  }

  void _openFolderSort() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sort by', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _sIcon(Icons.calendar_today, 'Date', 0, setSt),
                  _sIcon(Icons.sort_by_alpha, 'Name', 1, setSt),
                  _sIcon(Icons.timer, 'Length', 2, setSt),
                  _sIcon(Icons.sd_storage, 'Size', 3, setSt),
                ],
              ),
              const Divider(height: 24, color: Colors.white24),
              if (_sortBy == 0) ...[
                _sTile('Newest', true, () {
                  setState(() => _sortAsc = true);
                  _applySort();
                  Navigator.pop(ctx);
                }),
                _sTile('Oldest', false, () {
                  setState(() => _sortAsc = false);
                  _applySort();
                  Navigator.pop(ctx);
                }),
              ] else ...[
                _sTile('Ascending', true, () {
                  setState(() => _sortAsc = true);
                  _applySort();
                  Navigator.pop(ctx);
                }),
                _sTile('Descending', false, () {
                  setState(() => _sortAsc = false);
                  _applySort();
                  Navigator.pop(ctx);
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sIcon(IconData icon, String label, int idx, StateSetter setSt) {
    final sel = _sortBy == idx;
    return GestureDetector(
      onTap: () => setSt(() => _sortBy = idx),
      child: Column(
        children: [
          CircleAvatar(
            backgroundColor: sel ? widget.accent : Colors.white12,
            child: Icon(icon, color: sel ? Colors.black : Colors.white),
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _sTile(String label, bool asc, VoidCallback onTap) {
    final sel = _sortAsc == asc;
    return ListTile(
      title: Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white)),
      trailing: sel ? Icon(Icons.check, color: widget.accent) : null,
      onTap: onTap,
    );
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
            title: Text(widget.folder.name),
            actions: [
              IconButton(icon: const Icon(Icons.swap_vert, color: Colors.white), onPressed: _openFolderSort),
            ],
          ),
          body: ListView.builder(
            itemCount: _list.length,
            itemBuilder: (_, i) {
              final item = _list[i];
              return ValueListenableBuilder<AssetEntity?>(
                valueListenable: GlobalAudio.currentSong,
                builder: (_, playingSong, __) {
                  final bool isPlayingThisSong = !widget.isVid && playingSong?.id == item.id;
                  return ListTile(
                    leading: widget.isVid
                        ? SizedBox(
                            width: 100,
                            height: 58,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: AssetThumbWidget(asset: item, width: 200, height: 120),
                            ),
                          )
                        : (isPlayingThisSong
                            ? _MiniPlayingBars(color: widget.accent)
                            : Icon(Icons.music_note, color: widget.accent)),
                    title: Text(
                      item.title ?? 'File',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isPlayingThisSong ? widget.accent : Colors.white,
                        fontWeight: isPlayingThisSong ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    onTap: () {
                      if (widget.isVid) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SwipeVideoPlayer(
                              videos: _list,
                              initialIndex: i,
                              accent: widget.accent,
                              favIds: widget.favIds,
                              onToggleFav: widget.onToggleFav,
                            ),
                          ),
                        );
                      } else {
                        GlobalAudio.playList(_list, i);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => VinylAudioPlayer(
                              accent: widget.accent,
                              wall: widget.wall,
                              opacity: widget.op,
                              blur: widget.bl,
                                                            favIds: widget.favIds,
                              songArts: widget.songArts,
                              onToggleFav: widget.onToggleFav,
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class PlaylistTabView extends StatefulWidget {
  final bool isVid;
  final List<AssetEntity> allItems;
  final Set<String> favIds;
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Map<String, String> songArts;
  final Function(String) onToggleFav;

  const PlaylistTabView({
    super.key,
    required this.isVid,
    required this.allItems,
    required this.favIds,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.songArts,
    required this.onToggleFav,
  });

  @override
  State<PlaylistTabView> createState() => _PlaylistTabViewState();
}

class _PlaylistTabViewState extends State<PlaylistTabView> {
  List<String> _names = ['Favorites'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() => _names = p.getStringList(widget.isVid ? 'vid_playlists' : 'aud_playlists') ?? ['Favorites']);
  }

  Future<void> _createPlaylist() async {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('New Playlist'),
        content: TextField(controller: c, decoration: const InputDecoration(hintText: 'Playlist name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final n = c.text.trim();
              if (n.isNotEmpty && !_names.contains(n)) {
                _names.add(n);
                final p = await SharedPreferences.getInstance();
                await p.setStringList(widget.isVid ? 'vid_playlists' : 'aud_playlists', _names);
                setState(() {});
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text('Create', style: TextStyle(color: widget.accent)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: widget.accent, child: const Icon(Icons.add, color: Colors.black)),
          title: const Text('Create new playlist', style: TextStyle(fontWeight: FontWeight.bold)),
          onTap: _createPlaylist,
        ),
        ..._names.map((name) {
          final isFav = name == 'Favorites';
          final count = isFav ? widget.allItems.where((e) => widget.favIds.contains(e.id)).length : 0;
          return ListTile(
            leading: Icon(isFav ? Icons.favorite : Icons.playlist_play, color: widget.accent, size: 32),
            title: Text(name),
            subtitle: Text(isFav ? '$count items' : 'Tap to open', style: const TextStyle(color: Colors.white54, fontSize: 12)),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlaylistDetailScreen(
                  name: name,
                  isVid: widget.isVid,
                  allItems: widget.allItems,
                  favIds: widget.favIds,
                  accent: widget.accent,
                  wall: widget.wall,
                  op: widget.op,
                  bl: widget.bl,
                  songArts: widget.songArts,
                  onToggleFav: widget.onToggleFav,
                ),
              ),
            ).then((_) => setState(() {})),
          );
        }),
      ],
    );
  }
}

class PlaylistDetailScreen extends StatefulWidget {
  final String name;
  final bool isVid;
  final List<AssetEntity> allItems;
  final Set<String> favIds;
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Map<String, String> songArts;
  final Function(String) onToggleFav;

  const PlaylistDetailScreen({
    super.key,
    required this.name,
    required this.isVid,
    required this.allItems,
    required this.favIds,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.songArts,
    required this.onToggleFav,
  });

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  List<String> _ids = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() => _ids = p.getStringList('${widget.isVid ? 'vpl_' : 'apl_'}${widget.name}') ?? []);
  }

  Future<void> _addItems() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => ListView.builder(
          itemCount: widget.allItems.length,
          itemBuilder: (_, i) {
            final item = widget.allItems[i];
            final sel = _ids.contains(item.id);
            return CheckboxListTile(
              activeColor: widget.accent,
              value: sel,
              title: Text(item.title ?? 'Item', maxLines: 1, overflow: TextOverflow.ellipsis),
              onChanged: (v) async {
                setSt(() => v == true ? _ids.add(item.id) : _ids.remove(item.id));
                final p = await SharedPreferences.getInstance();
                await p.setStringList('${widget.isVid ? 'vpl_' : 'apl_'}${widget.name}', _ids);
                setState(() {});
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.name == 'Favorites'
        ? widget.allItems.where((e) => widget.favIds.contains(e.id)).toList()
        : widget.allItems.where((e) => _ids.contains(e.id)).toList();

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
            title: Text(widget.name),
            actions: [
              if (widget.name != 'Favorites')
                IconButton(icon: Icon(Icons.add, color: widget.accent), onPressed: _addItems),
            ],
          ),
          body: ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, i) => ListTile(
              leading: Icon(widget.isVid ? Icons.video_file : Icons.music_note, color: widget.accent),
              title: Text(items[i].title ?? 'Item', maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () {
                if (widget.isVid) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SwipeVideoPlayer(
                        videos: items,
                        initialIndex: i,
                        accent: widget.accent,
                        favIds: widget.favIds,
                        onToggleFav: widget.onToggleFav,
                      ),
                    ),
                  );
                } else {
                  GlobalAudio.playList(items, i);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => VinylAudioPlayer(
                        accent: widget.accent,
                        wall: widget.wall,
                        opacity: widget.op,
                        blur: widget.bl,
                        favIds: widget.favIds,
                        songArts: widget.songArts,
                        onToggleFav: widget.onToggleFav,
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

class MediaSearchDelegate extends SearchDelegate {
  final List<AssetEntity> items;
  final bool isVid;
  final Color accent;
  final String? wall;
  final double op;
  final double bl;
  final Set<String> favIds;
  final Map<String, String> songArts;
  final Function(String) onToggleFav;

  MediaSearchDelegate({
    required this.items,
    required this.isVid,
    required this.accent,
    required this.wall,
    required this.op,
    required this.bl,
    required this.favIds,
    required this.songArts,
    required this.onToggleFav,
  });

  @override
  ThemeData appBarTheme(BuildContext context) => ThemeData.dark().copyWith(scaffoldBackgroundColor: Colors.black);

  @override
  List<Widget>? buildActions(BuildContext context) => [IconButton(icon: const Icon(Icons.clear), onPressed: () => query = '')];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => _list(context);

  @override
  Widget buildSuggestions(BuildContext context) => _list(context);

  Widget _list(BuildContext context) {
    final res = items.where((e) => (e.title ?? '').toLowerCase().contains(query.toLowerCase())).toList();
    return ListView.builder(
            itemCount: res.length,
      itemBuilder: (_, i) => ListTile(
        leading: Icon(isVid ? Icons.video_file : Icons.music_note, color: accent),
        title: Text(res[i].title ?? 'Unknown'),
        onTap: () {
          close(context, null);
          if (isVid) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SwipeVideoPlayer(
                  videos: res,
                  initialIndex: i,
                  accent: accent,
                  favIds: favIds,
                  onToggleFav: onToggleFav,
                ),
              ),
            );
          } else {
            GlobalAudio.playList(res, i);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => VinylAudioPlayer(
                  accent: accent,
                  wall: wall,
                  opacity: op,
                  blur: bl,
                  favIds: favIds,
                  songArts: songArts,
                  onToggleFav: onToggleFav,
                ),
              ),
            );
          }
        },
      ),
    );
  }
}

