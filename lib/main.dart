import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MyPlayitApp());
}

class MyPlayitApp extends StatefulWidget {
  const MyPlayitApp({super.key});

  @override
  State<MyPlayitApp> createState() => _MyPlayitAppState();
}

class _MyPlayitAppState extends State<MyPlayitApp> {
  Color _accentColor = const Color(0xFF00E676);
  bool _isDark = true;
  String? _wallpaperPath;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _accentColor = Color(prefs.getInt('accentColor') ?? 0xFF00E676);
      _isDark = prefs.getBool('isDark') ?? true;
      _wallpaperPath = prefs.getString('wallpaperPath');
    });
  }

  Future<void> _updateTheme(Color color, bool isDark, String? wallpaper) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('accentColor', color.value);
    await prefs.setBool('isDark', isDark);
    if (wallpaper != null) {
      await prefs.setString('wallpaperPath', wallpaper);
    } else {
      await prefs.remove('wallpaperPath');
    }
    setState(() {
      _accentColor = color;
      _isDark = isDark;
      _wallpaperPath = wallpaper;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PLAYit Pro',
      debugShowCheckedModeBanner: false,
      theme: (_isDark ? ThemeData.dark() : ThemeData.light()).copyWith(
        primaryColor: _accentColor,
        colorScheme: (_isDark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
          primary: _accentColor,
          secondary: _accentColor,
        ),
        scaffoldBackgroundColor: _wallpaperPath != null ? Colors.transparent : (_isDark ? const Color(0xFF121212) : Colors.white),
      ),
      home: HomeScreen(
        accentColor: _accentColor,
        isDark: _isDark,
        wallpaperPath: _wallpaperPath,
        onThemeChanged: _updateTheme,
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final Color accentColor;
  final bool isDark;
  final String? wallpaperPath;
  final Function(Color, bool, String?) onThemeChanged;

  const HomeScreen({
    super.key,
    required this.accentColor,
    required this.isDark,
    required this.wallpaperPath,
    required this.onThemeChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetchMedia();
  }

  Future<void> _fetchMedia() async {
    setState(() => _loading = true);
    await [Permission.videos, Permission.audio, Permission.storage].request();
    final PermissionState ps = await PhotoManager.requestPermissionExtend();
    if (ps.isAuth || ps.hasAccess) {
      final videoPaths = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true);
      if (videoPaths.isNotEmpty) {
        _videos = await videoPaths.first.getAssetListRange(start: 0, end: 500);
      }
      final audioPaths = await PhotoManager.getAssetPathList(type: RequestType.audio, onlyAll: true);
      if (audioPaths.isNotEmpty) {
        _audios = await audioPaths.first.getAssetListRange(start: 0, end: 500);
      }
    }
    setState(() => _loading = false);
  }

  void _openThemeSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: widget.isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        final colors = [
          const Color(0xFF00E676),
          const Color(0xFF00B0FF),
          const Color(0xFFD500F9),
          const Color(0xFFFF3D00),
          const Color(0xFFFFD600),
        ];
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Themes & Wallpaper', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 15),
              const Text('Theme Color Chunein:'),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: colors.map((c) => GestureDetector(
                  onTap: () {
                    widget.onThemeChanged(c, widget.isDark, widget.wallpaperPath);
                    Navigator.pop(context);
                  },
                  child: CircleAvatar(
                    backgroundColor: c,
                    radius: 20,
                    child: widget.accentColor.value == c.value ? const Icon(Icons.check, color: Colors.black) : null,
                  ),
                )).toList(),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Dark Mode'),
                  Switch(
                    value: widget.isDark,
                    activeColor: widget.accentColor,
                    onChanged: (val) {
                      widget.onThemeChanged(widget.accentColor, val, widget.wallpaperPath);
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black),
                      icon: const Icon(Icons.wallpaper),
                      label: const Text('Gallery se Wallpaper Lagayein'),
                      onPressed: () async {
                        final picker = ImagePicker();
                        final picked = await picker.pickImage(source: ImageSource.gallery);
                        if (picked != null) {
                          widget.onThemeChanged(widget.accentColor, widget.isDark, picked.path);
                        }
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ),
                  if (widget.wallpaperPath != null) ...[
                    const SizedBox(width: 10),
                    IconButton(
                      icon: const Icon(Icons.delete, color: Colors.redAccent),
                      onPressed: () {
                        widget.onThemeChanged(widget.accentColor, widget.isDark, null);
                        Navigator.pop(context);
                      },
                    )
                  ]
                ],
              )
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: widget.wallpaperPath != null
          ? BoxDecoration(
              image: DecorationImage(
                image: FileImage(File(widget.wallpaperPath!)),
                fit: BoxFit.cover,
                colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.55), BlendMode.darken),
              ),
            )
          : null,
      child: Scaffold(
        backgroundColor: widget.wallpaperPath != null ? Colors.transparent : null,
        appBar: AppBar(
          backgroundColor: widget.wallpaperPath != null ? Colors.black54 : null,
          title: Row(
            children: [
              Icon(Icons.play_circle_fill, color: widget.accentColor, size: 28),
              const SizedBox(width: 8),
              Text('PLAYit Pro', style: TextStyle(color: widget.accentColor, fontWeight: FontWeight.bold)),
            ],
          ),
          actions: [
            IconButton(icon: Icon(Icons.color_lens, color: widget.accentColor), onPressed: _openThemeSheet),
            IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchMedia),
          ],
        ),
        body: _loading
            ? Center(child: CircularProgressIndicator(color: widget.accentColor))
            : _currentIndex == 0
                ? _buildList(_videos, true)
                : _buildList(_audios, false),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _currentIndex,
          selectedItemColor: widget.accentColor,
          backgroundColor: widget.wallpaperPath != null ? Colors.black87 : (widget.isDark ? const Color(0xFF1E1E1E) : Colors.white),
          onTap: (index) => setState(() => _currentIndex = index),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.video_library), label: 'Videos'),
            BottomNavigationBarItem(icon: Icon(Icons.music_note), label: 'MP3 Music'),
          ],
        ),
      ),
    );
  }

  Widget _buildList(List<AssetEntity> items, bool isVideo) {
    if (items.isEmpty) {
      return Center(child: Text(isVideo ? 'Koi video nahi mila' : 'Koi MP3 song nahi mila'));
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: widget.accentColor.withOpacity(0.2),
            child: Icon(isVideo ? Icons.play_arrow : Icons.music_note, color: widget.accentColor),
          ),
          
