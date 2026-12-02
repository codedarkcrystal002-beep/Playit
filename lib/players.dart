import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

class GlobalAudio {
  static final AudioPlayer player = AudioPlayer();
  static List<AssetEntity> queue = [];
  static int index = 0;
  static final ValueNotifier<AssetEntity?> currentSong = ValueNotifier(null);

  static Future<void> playList(List<AssetEntity> list, int idx) async {
    queue = list;
    index = idx;
    final song = list[idx];
    currentSong.value = song;
    final f = await song.file;
    if (f == null) return;
    await player.setAudioSource(AudioSource.file(f.path, tag: MediaItem(id: song.id, title: song.title ?? 'Music', artist: 'PLAYit Pro')));
    player.play();
  }

  static void next() { if (queue.isNotEmpty) playList(queue, (index + 1) % queue.length); }
  static void prev() { if (queue.isNotEmpty) playList(queue, (index - 1 + queue.length) % queue.length); }
}

class SwipeVideoPlayer extends StatefulWidget {
  final File file;
  final String title;
  final Color accent;
  const SwipeVideoPlayer({super.key, required this.file, required this.title, required this.accent});
  @override
  State<SwipeVideoPlayer> createState() => _SwipeVideoPlayerState();
}

class _SwipeVideoPlayerState extends State<SwipeVideoPlayer> {
  late VideoPlayerController _vc;
  ChewieController? _cc;
  double _bright = 1.0;
  double _vol = 0.8;
  String? _hud;

  @override
  void initState() {
    super.initState();
    GlobalAudio.player.pause();
    _init();
  }

  Future<void> _init() async {
    _vc = VideoPlayerController.file(widget.file);
    await _vc.initialize();
    await _vc.setVolume(_vol);
    _cc = ChewieController(videoPlayerController: _vc, autoPlay: true, materialProgressColors: ChewieProgressColors(playedColor: widget.accent, handleColor: widget.accent));
    setState(() {});
  }

  @override
  void dispose() { _vc.dispose(); _cc?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title, style: const TextStyle(fontSize: 15)), backgroundColor: Colors.black),
      body: GestureDetector(
        onVerticalDragUpdate: (d) async {
          final delta = -d.delta.dy / 250;
          if (d.localPosition.dx < w / 2) {
            _bright = (_bright + delta).clamp(0.1, 1.0);
            setState(() => _hud = 'Brightness: ${(_bright * 100).toInt()}%');
          } else {
            _vol = (_vol + delta).clamp(0.0, 1.0);
            await _vc.setVolume(_vol);
            setState(() => _hud = 'Volume: ${(_vol * 100).toInt()}%');
          }
        },
        onVerticalDragEnd: (_) => Future.delayed(const Duration(milliseconds: 600), () { if (mounted) setState(() => _hud = null); }),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _cc != null ? Chewie(controller: _cc!) : CircularProgressIndicator(color: widget.accent),
            IgnorePointer(child: Container(color: Colors.black.withValues(alpha: 1.0 - _bright))),
            if (_hud != null)
              Container(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)), child: Text(_hud!, style: TextStyle(color: widget.accent, fontSize: 18, fontWeight: FontWeight.bold))),
          ],
        ),
      ),
    );
  }
}

class VinylAudioPlayer extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double opacity;
  final double blur;
  final Set<String> favIds;
  final Map<String, String> songArts;
  final Function(String) onToggleFav;
  const VinylAudioPlayer({super.key, required this.accent, required this.wall, required this.opacity, required this.blur, required this.favIds, required this.songArts, required this.onToggleFav});
  @override
  State<VinylAudioPlayer> createState() => _VinylAudioPlayerState();
}

class _VinylAudioPlayerState extends State<VinylAudioPlayer> with SingleTickerProviderStateMixin {
  bool _loop = false;
  late AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
    GlobalAudio.player.playerStateStream.listen((s) {
      if (mounted) s.playing ? _spin.repeat() : _spin.stop();
      if (s.processingState == ProcessingState.completed && !_loop) GlobalAudio.next();
    });
  }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() { _spin.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AssetEntity?>(
      valueListenable: GlobalAudio.currentSong,
      builder: (_, song, __) {
        if (song == null) return const Scaffold();
        final isFav = widget.favIds.contains(song.id);
        final artPath = widget.songArts[song.id];
        return Container(
          decoration: BoxDecoration(color: const Color(0xFF141810), image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
            child: Scaffold(
              backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.opacity : 0.0),
              appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, centerTitle: true, title: Text(song.title ?? 'Unknown', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16))),
              body: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  RotationTransition(
                    turns: _spin,
                    child: Container(
                      width: 230, height: 230,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF1A1A1A), border: Border.all(color: widget.accent.withValues(alpha: 0.6), width: 3)),
                      child: Center(
                        child: Container(
                          width: 95, height: 95,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            image: artPath != null && File(artPath).existsSync() ? DecorationImage(image: FileImage(File(artPath)), fit: BoxFit.cover) : null,
                            gradient: artPath == null ? SweepGradient(colors: [widget.accent, Colors.blueAccent, Colors.purpleAccent, widget.accent]) : null,
                          ),
                          child: const Center(child: CircleAvatar(radius: 10, backgroundColor: Colors.black)),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? widget.accent : Colors.white70, size: 32),
                    onPressed: () { widget.onToggleFav(song.id); setState(() {}); },
                  ),
                  StreamBuilder<Duration>(
                    stream: GlobalAudio.player.positionStream,
                    builder: (_, snap) {
                      final pos = snap.data ?? Duration.zero;
                      final dur = GlobalAudio.player.duration ?? const Duration(seconds: 1);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(children: [
                          Slider(activeColor: Colors.white, inactiveColor: Colors.white24, value: pos.inSeconds.toDouble().clamp(0, dur.inSeconds.toDouble()), max: dur.inSeconds.toDouble() > 0 ? dur.inSeconds.toDouble() : 1, onChanged: (v) => GlobalAudio.player.seek(Duration(seconds: v.toInt()))),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(_fmt(pos)), Text(_fmt(dur))]),
                        ]),
                      );
                    },
                  ),
                  StreamBuilder<PlayerState>(
                    stream: GlobalAudio.player.playerStateStream,
                    builder: (_, snap) {
                      final playing = snap.data?.playing ?? false;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(icon: Icon(_loop ? Icons.repeat_one : Icons.repeat, color: _loop ? widget.accent : Colors.white70), onPressed: () { setState(() => _loop = !_loop); GlobalAudio.player.setLoopMode(_loop ? LoopMode.one : LoopMode.off); }),
                          IconButton(icon: const Icon(Icons.skip_previous, size: 36), onPressed: GlobalAudio.prev),
                          GestureDetector(onTap: () => playing ? GlobalAudio.player.pause() : GlobalAudio.player.play(), child: CircleAvatar(radius: 32, backgroundColor: Colors.white, child: Icon(playing ? Icons.pause : Icons.play_arrow, color: Colors.black, size: 36))),
                          IconButton(icon: const Icon(Icons.skip_next, size: 36), onPressed: GlobalAudio.next),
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
      
                  
                
              
            
          
        
                    
            
          
        
      
    
                      
                  
                
              
            
          
        
      
    
  
      
      
      
      
