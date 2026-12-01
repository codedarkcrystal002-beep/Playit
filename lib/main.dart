import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  runApp(const MyPlayitApp());
}

class MyPlayitApp extends StatelessWidget {
  const MyPlayitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My PLAYit',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        primaryColor: Colors.greenAccent,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF1E1E1E)),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  List<AssetEntity> _videos = [];
  List<AssetEntity> _audios = [];
  bool _loading = true;
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    _fetchMedia();
  }

  Future<void> _fetchMedia() async {
    setState(() {
      _loading = true;
      _permissionDenied = false;
    });

    await [
      Permission.videos,
      Permission.audio,
      Permission.storage,
    ].request();

    final PermissionState ps = await PhotoManager.requestPermissionExtend();
    if (ps.isAuth || ps.hasAccess) {
      final List<AssetPathEntity> videoPaths = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true);
      if (videoPaths.isNotEmpty) {
        _videos = await videoPaths.first.getAssetListRange(start: 0, end: 500);
      }
      final List<AssetPathEntity> audioPaths = await PhotoManager.getAssetPathList(type: RequestType.audio, onlyAll: true);
      if (audioPaths.isNotEmpty) {
        _audios = await audioPaths.first.getAssetListRange(start: 0, end: 500);
      }
    } else {
      _permissionDenied = true;
    }
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PLAYit Clone', style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchMedia)
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.greenAccent))
          : _permissionDenied
              ? Center(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.greenAccent, foregroundColor: Colors.black),
                    onPressed: () => openAppSettings(),
                    child: const Text('Storage Permission Allow Karein'),
                  ),
                )
              : _currentIndex == 0
                  ? _buildList(_videos, true)
                  : _buildList(_audios, false),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        selectedItemColor: Colors.greenAccent,
        backgroundColor: const Color(0xFF1E1E1E),
        onTap: (index) => setState(() => _currentIndex = index),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.video_library), label: 'Videos'),
          BottomNavigationBarItem(icon: Icon(Icons.music_note), label: 'MP3 Music'),
        ],
      ),
    );
  }

  Widget _buildList(List<AssetEntity> items, bool isVideo) {
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(isVideo ? 'Koi video nahi mila' : 'Koi MP3 song nahi mila'),
            const SizedBox(height: 15),
            ElevatedButton(
              onPressed: () => openAppSettings(),
              child: const Text('App Permissions Check Karein'),
            )
          ],
        ),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: Colors.greenAccent.withOpacity(0.2),
            child: Icon(isVideo ? Icons.play_arrow : Icons.music_note, color: Colors.greenAccent),
          ),
          title: Text(item.title ?? 'Unknown File', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}'),
          onTap: () async {
            final File? file = await item.file;
            if (file != null && context.mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => isVideo
                      ? VideoPlayerScreen(file: file, title: item.title ?? 'Video')
                      : AudioPlayerScreen(file: file, title: item.title ?? 'Audio'),
                ),
              );
            }
          },
        );
      },
    );
  }
}

class VideoPlayerScreen extends StatefulWidget {
  final File file;
  final String title;
  const VideoPlayerScreen({super.key, required this.file, required this.title});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoPlayerController _videoController;
  ChewieController? _chewieController;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    _videoController = VideoPlayerController.file(widget.file);
    await _videoController.initialize();
    _chewieController = ChewieController(
      videoPlayerController: _videoController,
      autoPlay: true,
      looping: false,
      allowFullScreen: true,
    );
    setState(() {});
  }

  @override
  void dispose() {
    _videoController.dispose();
    _chewieController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title), backgroundColor: Colors.black),
      body: Center(
        child: _chewieController != null && _chewieController!.videoPlayerController.value.isInitialized
            ? Chewie(controller: _chewieController!)
            : const CircularProgressIndicator(color: Colors.greenAccent),
      ),
    );
  }
}

class AudioPlayerScreen extends StatefulWidget {
  final File file;
  final String title;
  const AudioPlayerScreen({super.key, required this.file, required this.title});

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _initAudio();
  }

  Future<void> _initAudio() async {
    await _audioPlayer.setFilePath(widget.file.path);
    _audioPlayer.play();
    setState(() => _isPlaying = true);
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Now Playing')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.album, size: 150, color: Colors.greenAccent),
            const SizedBox(height: 30),
            Text(widget.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 40),
            IconButton(
              iconSize: 70,
              color: Colors.greenAccent,
              icon: Icon(_isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled),
              onPressed: () {
                if (_isPlaying) {
                  _audioPlayer.pause();
                } else {
                  _audioPlayer.play();
                }
                setState(() => _isPlaying = !_isPlaying);
              },
            ),
          ],
        ),
      ),
    );
  }
}
