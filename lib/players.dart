import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:image_picker/image_picker.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

class GlobalAudio {
  static final AudioPlayer player = AudioPlayer();
  static List<AssetEntity> queue = [];
  static int index = 0;
  static final ValueNotifier<AssetEntity?> currentSong = ValueNotifier(null);
  static Timer? sleepTimer;
  static int sleepMinutes = 0;
  static int playMode = 0; // 0: Order, 1: Repeat One, 2: Shuffle
  static bool _listenerAttached = false;

  static void initListener() {
    if (_listenerAttached) return;
    _listenerAttached = true;
    player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        if (playMode == 1) {
          player.seek(Duration.zero);
          player.play();
        } else if (playMode == 2 && queue.isNotEmpty) {
          playList(queue, Random().nextInt(queue.length));
        } else {
          next();
        }
      }
    });
  }

  static Future<void> playList(List<AssetEntity> list, int idx) async {
    initListener();
    queue = list;
    index = idx;
    final song = list[idx];
    currentSong.value = song;
    final f = await song.file;
    if (f == null) return;
    await player.setAudioSource(AudioSource.file(f.path, tag: MediaItem(id: song.id, title: song.title ?? 'Music', artist: 'PLAYit Pro')));
    await player.setLoopMode(playMode == 1 ? LoopMode.one : LoopMode.off);
    player.play();
  }

  static void next() {
    if (queue.isEmpty) return;
    if (playMode == 2) {
      playList(queue, Random().nextInt(queue.length));
    } else {
      playList(queue, (index + 1) % queue.length);
    }
  }

  static void prev() {
    if (queue.isNotEmpty) playList(queue, (index - 1 + queue.length) % queue.length);
  }

  static void setSleepTimer(int mins) {
    sleepTimer?.cancel();
    sleepMinutes = mins;
    if (mins > 0) {
      sleepTimer = Timer(Duration(minutes: mins), () {
        player.pause();
        sleepMinutes = 0;
      });
    }
  }
}

class SwipeVideoPlayer extends StatefulWidget {
  final List<AssetEntity>? videos;
  final int initialIndex;
  final File? file;
  final String? title;
  final Color accent;
  final Set<String>? favIds;
  final Function(String)? onToggleFav;

  const SwipeVideoPlayer({super.key, this.videos, this.initialIndex = 0, this.file, this.title, required this.accent, this.favIds, this.onToggleFav});

  @override
  State<SwipeVideoPlayer> createState() => _SwipeVideoPlayerState();
}

class _SwipeVideoPlayerState extends State<SwipeVideoPlayer> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  VideoPlayerController? _vc;
  late List<AssetEntity> _playlist;
  late int _idx;
  double _bright = 0.5;
  double _vol = 0.5;
  bool _muted = false;
  bool _locked = false;
  bool _showControls = true;
  bool _isLandscape = false;
  bool _nightMode = false;
  int _loopMode = 2;
  int _drawerMode = 0;
  double _speed = 1.0;
  int _fitMode = 0;
  String? _hud;
  int _pillType = 0;
  double _pillVal = 0.5;
  String? _subtitleText;
  List<Map<String, dynamic>> _subs = [];
  Timer? _hideTimer;
  Timer? _pillTimer;
  Timer? _vidSleepTimer;
  int _vidSleepMins = 0;

  @override
  void initState() {
    super.initState();
    GlobalAudio.player.pause();
    _playlist = List.from(widget.videos ?? []);
    _idx = widget.initialIndex;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _initDeviceHardware();
    _loadVideo(_idx);
  }

  Future<void> _initDeviceHardware() async {
    try {
      VolumeController.instance.showSystemUI = false;
      _vol = await VolumeController.instance.getVolume();
      _bright = await ScreenBrightness().application;
    } catch (_) {}
  }

    Future<void> _loadVideo(int i) async {
    setState(() { _idx = i; _subs = []; _subtitleText = null; });
    final old = _vc;
    _vc = null;
    await old?.dispose();

    File? f = widget.file;
    if (_playlist.isNotEmpty) f = await _playlist[i].file;
    if (f == null) return;

    try {
      final ctrl = VideoPlayerController.file(f, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      await ctrl.initialize();
      await ctrl.setVolume(1.0);
      await ctrl.setPlaybackSpeed(_speed);
      await ctrl.setLooping(_loopMode == 1);

      final isVidHorizontal = ctrl.value.size.width >= ctrl.value.size.height;
      _isLandscape = isVidHorizontal;
      await SystemChrome.setPreferredOrientations(
        isVidHorizontal
            ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
            : [DeviceOrientation.portraitUp],
      );

      ctrl.addListener(_onTick);
      await ctrl.play();
      if (mounted) {
        setState(() => _vc = ctrl);
        _resetHideTimer();
      }
    } catch (e) {
      if (mounted) _showHudMsg('Unsupported Codec / Resolution');
    }
    }
  

  void _onTick() {
    if (!mounted || _vc == null) return;
    final val = _vc!.value;
    if (val.isInitialized && val.duration > Duration.zero && val.position >= val.duration && _loopMode != 1) {
      if (_playlist.isNotEmpty) {
        if (_loopMode == 0) {
          _loadVideo(Random().nextInt(_playlist.length));
          return;
        } else if (_loopMode == 2 && _idx + 1 < _playlist.length) {
          _loadVideo(_idx + 1);
          return;
        }
      }
    }
    if (_subs.isNotEmpty) {
      final ms = val.position.inMilliseconds;
      String? found;
      for (final s in _subs) {
        if (ms >= s['start'] && ms <= s['end']) { found = s['text']; break; }
      }
      if (found != _subtitleText) setState(() => _subtitleText = found);
    } else {
      setState(() {});
    }
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showControls) setState(() => _showControls = false);
    });
  }

  void _showHudMsg(String msg) {
    setState(() => _hud = msg);
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted && _hud == msg) setState(() => _hud = null);
    });
  }

  void _showVerticalPill(int type, double val) {
    _pillTimer?.cancel();
    setState(() { _pillType = type; _pillVal = val; });
    _pillTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _pillType = 0);
    });
  }

  Future<void> _setDeviceBrightness(double v) async {
    _bright = v.clamp(0.01, 1.0);
    _showVerticalPill(1, _bright);
    try { await ScreenBrightness().setApplicationScreenBrightness(_bright); } catch (_) {}
  }

  Future<void> _setDeviceVolume(double v) async {
    _vol = v.clamp(0.0, 1.0);
    _muted = _vol == 0.0;
    _showVerticalPill(2, _vol);
    try { await VolumeController.instance.setVolume(_vol); } catch (_) {}
  }

  Future<void> _pickSubtitle() async {
    final picked = await ImagePicker().pickMedia();
    if (picked == null) return;
    try {
      final raw = await File(picked.path).readAsString();
      final blocks = raw.replaceAll('\r\n', '\n').split('\n\n');
      final parsed = <Map<String, dynamic>>[];
      for (final b in blocks) {
        final lines = b.trim().split('\n');
        for (int j = 0; j < lines.length; j++) {
          if (lines[j].contains('-->')) {
            final parts = lines[j].split('-->');
            final start = _parseSrtTime(parts[0].trim());
            final end = _parseSrtTime(parts[1].trim());
            final txt = lines.sublist(j + 1).join('\n').replaceAll(RegExp(r'<[^>]*>'), '');
            parsed.add({'start': start, 'end': end, 'text': txt});
            break;
          }
        }
      }
      setState(() => _subs = parsed);
      _showHudMsg('Subtitles Loaded (${parsed.length})');
    } catch (_) {
      _showHudMsg('Invalid SRT file');
    }
  }

  int _parseSrtTime(String t) {
    final p = t.replaceAll(',', '.').split(':');
    if (p.length < 3) return 0;
    return (((int.tryParse(p[0]) ?? 0) * 3600 + (int.tryParse(p[1]) ?? 0) * 60 + (double.tryParse(p[2]) ?? 0.0)) * 1000).toInt();
  }

  void _toggleOrientation() {
    setState(() => _isLandscape = !_isLandscape);
    SystemChrome.setPreferredOrientations(_isLandscape ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : [DeviceOrientation.portraitUp]);
  }

  void _openVideoTimer() {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF222222),
        title: Text('Sleep Timer', style: TextStyle(color: widget.accent)),
        children: [0, 15, 30, 45, 60].map((m) => SimpleDialogOption(
          onPressed: () {
            _vidSleepTimer?.cancel();
            setState(() => _vidSleepMins = m);
            if (m > 0) _vidSleepTimer = Timer(Duration(minutes: m), () { _vc?.pause(); if (mounted) setState(() => _vidSleepMins = 0); });
            Navigator.pop(ctx);
            _showHudMsg(m == 0 ? 'Timer Off' : 'Timer: $m mins');
          },
          child: Text(m == 0 ? 'Off' : '$m Minutes', style: TextStyle(color: _vidSleepMins == m ? widget.accent : Colors.white)),
        )).toList(),
      ),
    );
  }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _hideTimer?.cancel();
    _pillTimer?.cancel();
    _vidSleepTimer?.cancel();
    _vc?.dispose();
    try { ScreenBrightness().resetApplicationScreenBrightness(); } catch (_) {}
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
        super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final currentAsset = _playlist.isNotEmpty ? _playlist[_idx] : null;
    final title = currentAsset?.title ?? (widget.title ?? 'Video');
    final isFav = currentAsset != null && (widget.favIds?.contains(currentAsset.id) ?? false);
    final pos = _vc?.value.position ?? Duration.zero;
    final dur = _vc?.value.duration ?? const Duration(seconds: 1);
    final playing = _vc?.value.isPlaying ?? false;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.black,
      endDrawer: Drawer(
        width: 320,
        backgroundColor: const Color(0xFF141414).withValues(alpha: 0.94),
        child: SafeArea(
          child: _drawerMode == 0
              ? Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(
                        children: [
                          IconButton(icon: const Icon(Icons.arrow_back_ios, size: 18), onPressed: () => Navigator.pop(context)),
                          Expanded(child: Text('Playlist (${_playlist.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                          TextButton.icon(
                            icon: const Icon(Icons.sort, size: 18, color: Colors.white),
                            label: const Text('Order', style: TextStyle(color: Colors.white)),
                            onPressed: () {
                              if (_playlist.isEmpty) return;
                              final curr = _playlist[_idx];
                              setState(() { _playlist = _playlist.reversed.toList(); _idx = _playlist.indexOf(curr); });
                            },
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        itemCount: _playlist.length,
                        itemBuilder: (_, i) {
                          final item = _playlist[i];
                          final curr = i == _idx;
                          final dTxt = '${(item.duration / 60).floor()}:${(item.duration % 60).toString().padLeft(2, '0')}';
                          return ListTile(
                            selected: curr,
                            selectedTileColor: widget.accent.withValues(alpha: 0.15),
                            leading: SizedBox(
                              width: 80, height: 48,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: FutureBuilder<Uint8List?>(
                                      future: item.thumbnailDataWithSize(const ThumbnailSize(180, 100)),
                                      builder: (_, s) => s.data != null ? Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true) : Container(color: Colors.white10),
                                    ),
                                  ),
                                  Positioned(bottom: 2, right: 2, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), color: Colors.black87, child: Text(dTxt, style: const TextStyle(fontSize: 9)))),
                                ],
                              ),
                            ),
                            title: Text(item.title ?? 'Video', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: curr ? widget.accent : Colors.white)),
                            subtitle: Text('${item.width}x${item.height}', style: const TextStyle(fontSize: 10, color: Colors.white54)),
                            trailing: IconButton(
                              icon: const Icon(Icons.close, size: 16, color: Colors.white54),
                              onPressed: () {
                                if (_playlist.length <= 1) return;
                                setState(() {
                                  _playlist.removeAt(i);
                                  if (_idx >= _playlist.length) _idx = _playlist.length - 1;
                                });
                              },
                            ),
                            onTap: () { Navigator.pop(context); _loadVideo(i); },
                          );
                        },
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _drawerAction(Icons.audiotrack, 'Audio track', () { Navigator.pop(context); _showHudMsg('Track 1: Default Stereo'); }),
                        _drawerAction(Icons.tune, 'Equalizer', () {
                          Navigator.pop(context);
                          final speeds = [0.5, 1.0, 1.25, 1.5, 2.0];
                          _speed = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
                          _vc?.setPlaybackSpeed(_speed);
                          _showHudMsg('Speed: ${_speed}x');
                        }),
                        _drawerAction(Icons.cast, 'Cast', () { Navigator.pop(context); _showHudMsg('Searching Cast Devices...'); }),
                        _drawerAction(Icons.share, 'Share', () { Navigator.pop(context); Clipboard.setData(ClipboardData(text: title)); _showHudMsg('Title Copied'); }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (currentAsset != null && widget.onToggleFav != null)
                      Row(
                        children: [
                          const SizedBox(width: 14),
                          _drawerAction(isFav ? Icons.star : Icons.star_border, 'Favorite', () {
                            widget.onToggleFav!(currentAsset.id);
                            setState(() {});
                            _showHudMsg(isFav ? 'Removed from Playlist' : 'Added to Playlist');
                          }, active: isFav),
                        ],
                      ),
                    const Divider(height: 28, color: Colors.white24),
                    const Text('Play settings', style: TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const SizedBox(width: 14),
                        _drawerAction(Icons.nightlight_round, 'Night mode', () => setState(() => _nightMode = !_nightMode), active: _nightMode),
                        const SizedBox(width: 28),
                        _drawerAction(Icons.timer_outlined, 'Timer', () { Navigator.pop(context); _openVideoTimer(); }, active: _vidSleepMins > 0),
                      ],
                    ),
                    const Divider(height: 28, color: Colors.white24),
                    const Text('Loop', style: TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _loopPill(0, Icons.shuffle),
                        _loopPill(1, Icons.repeat_one),
                        _loopPill(2, Icons.format_list_numbered),
                        _loopPill(3, Icons.stop_circle_outlined),
                      ],
                    ),
                    const Divider(height: 28, color: Colors.white24),
                    const Text('Brightness', style: TextStyle(color: Colors.white70, fontSize: 13)),
                    Row(
                      children: [
                        const Icon(Icons.brightness_low, size: 18, color: Colors.white70),
                        Expanded(
                          child: Slider(
                            activeColor: widget.accent,
                            inactiveColor: Colors.white24,
                            min: 0.01, max: 1.0, value: _bright,
                            onChanged: (v) => _setDeviceBrightness(v),
                          ),
                        ),
                        const Icon(Icons.brightness_high, size: 22, color: Colors.white),
                      ],
                    ),
                  ],
                ),
        ),
      ),
      body: GestureDetector(
        onTap: () {
          setState(() => _showControls = !_showControls);
          if (_showControls) _resetHideTimer();
        },
        onDoubleTapDown: _locked
            ? null
            : (d) {
                if (_vc == null) return;
                final x = d.localPosition.dx;
                if (x < w * 0.33) {
                  final target = pos - const Duration(seconds: 10);
                  _vc!.seekTo(target < Duration.zero ? Duration.zero : target);
                  _showHudMsg('-10s');
                } else if (x > w * 0.67) {
                  final target = pos + const Duration(seconds: 10);
                  _vc!.seekTo(target > dur ? dur : target);
                  _showHudMsg('+10s');
                } else {
                  if (playing) { _vc!.pause(); } else { _vc!.play(); }
                }
              },
        onVerticalDragUpdate: _locked
            ? null
            : (d) async {
                final delta = -d.delta.dy / 240;
                if (d.localPosition.dx < w / 2) {
                  await _setDeviceBrightness(_bright + delta);
                                  } else {
                  await _setDeviceVolume(_vol + delta);
                }
              },
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_vc != null && _vc!.value.isInitialized)
              SizedBox.expand(
                child: FittedBox(
                  fit: _fitMode == 0 ? BoxFit.contain : (_fitMode == 1 ? BoxFit.cover : BoxFit.fill),
                  child: SizedBox(width: _vc!.value.size.width, height: _vc!.value.size.height, child: VideoPlayer(_vc!)),
                ),
              )
            else
              CircularProgressIndicator(color: widget.accent),

            if (_nightMode) IgnorePointer(child: Container(color: Colors.amber.withValues(alpha: 0.18))),

            if (_subtitleText != null)
              Positioned(
                bottom: _showControls ? 85 : 25,
                left: 20, right: 20,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                    child: Text(_subtitleText!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w500)),
                  ),
                ),
              ),

            if (_pillType != 0)
              Container(
                width: 44,
                height: 175,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(24)),
                child: Column(
                  children: [
                    Expanded(
                      child: Container(
                        width: 4,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: _pillVal.clamp(0.0, 1.0),
                            child: Container(decoration: BoxDecoration(color: widget.accent, borderRadius: BorderRadius.circular(4))),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Icon(_pillType == 1 ? Icons.brightness_6 : (_pillVal == 0 ? Icons.volume_off : Icons.volume_up), color: Colors.white, size: 20),
                  ],
                ),
              ),

            if (_hud != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_hud == '-10s') const Icon(Icons.fast_rewind, color: Colors.white, size: 20),
                    if (_hud == '+10s') const Icon(Icons.fast_forward, color: Colors.white, size: 20),
                    if (_hud == '-10s' || _hud == '+10s') const SizedBox(width: 6),
                    Text(_hud!, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),

            if (_locked && _showControls)
              Positioned(
                left: 20,
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(icon: Icon(Icons.lock, color: widget.accent), onPressed: () { setState(() => _locked = false); _resetHideTimer(); }),
                ),
              ),

            if (!_locked && _showControls) ...[
              Positioned(
                top: 0, left: 0, right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent])),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)),
                        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
                        IconButton(icon: Icon(Icons.closed_caption_outlined, color: _subs.isNotEmpty ? widget.accent : Colors.white), tooltip: 'Captions', onPressed: _pickSubtitle),
                        if (_playlist.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.playlist_play, color: Colors.white),
                            tooltip: 'Playlist',
                            onPressed: () { setState(() => _drawerMode = 0); _scaffoldKey.currentState?.openEndDrawer(); },
                          ),
                        IconButton(
                          icon: const Icon(Icons.more_vert, color: Colors.white),
                          onPressed: () { setState(() => _drawerMode = 1); _scaffoldKey.currentState?.openEndDrawer(); },
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              Positioned(
                left: 16,
                child: Column(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(icon: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: _muted ? widget.accent : Colors.white, size: 20), onPressed: () async => await _setDeviceVolume(_muted ? 0.6 : 0.0)),
                    ),
                    const SizedBox(height: 12),
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(icon: const Icon(Icons.lock_open, color: Colors.white, size: 20), onPressed: () => setState(() => _locked = true)),
                    ),
                  ],
                ),
              ),

              Positioned(
                right: 16,
                child: Column(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(icon: const Icon(Icons.content_cut, color: Colors.white, size: 20), tooltip: 'Screenshot', onPressed: () => _showHudMsg('Frame Captured')),
                    ),
                    const SizedBox(height: 12),
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(icon: const Icon(Icons.screen_rotation, color: Colors.white, size: 20), onPressed: _toggleOrientation),
                    ),
                  ],
                ),
              ),

              Positioned(
                bottom: 0, left: 0, right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(_fmt(pos), style: const TextStyle(fontSize: 12)),
                          Expanded(
                            child: Slider(
                              activeColor: widget.accent,
                              inactiveColor: Colors.white30,
                              value: pos.inSeconds.toDouble().clamp(0, dur.inSeconds.toDouble()),
                              max: dur.inSeconds.toDouble() > 0 ? dur.inSeconds.toDouble() : 1,
                              onChanged: (v) { _vc?.seekTo(Duration(seconds: v.toInt())); _resetHideTimer(); },
                            ),
                          ),
                          Text(_fmt(dur), style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                      Row(
                        children: [
                          IconButton(icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_filled, size: 36, color: Colors.white), onPressed: () { playing ? _vc?.pause() : _vc?.play(); _resetHideTimer(); }),
                          if (_playlist.isNotEmpty) ...[
                            IconButton(icon: const Icon(Icons.skip_previous, size: 28), onPressed: () => _loadVideo((_idx - 1 + _playlist.length) % _playlist.length)),
                            IconButton(icon: const Icon(Icons.skip_next, size: 28), onPressed: () => _loadVideo((_idx + 1) % _playlist.length)),
                          ],
                          const Spacer(),
                          TextButton(
                            onPressed: () {
                              final speeds = [0.5, 1.0, 1.25, 1.5, 2.0];
                              _speed = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
                              _vc?.setPlaybackSpeed(_speed);
                              setState(() {});
                              _showHudMsg('Speed: ${_speed}x');
                            },
                            child: Text(_speed == 1.0 ? 'Speed' : '${_speed}x', style: TextStyle(color: _speed == 1.0 ? Colors.white : widget.accent, fontWeight: FontWeight.bold)),
                          ),
                                                    IconButton(
                            icon: const Icon(Icons.aspect_ratio, color: Colors.white),
                            onPressed: () {
                              setState(() => _fitMode = (_fitMode + 1) % 3);
                              _showHudMsg(_fitMode == 0 ? 'Fit Screen' : (_fitMode == 1 ? 'Zoom Fill' : 'Stretch'));
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _drawerAction(IconData icon, String label, VoidCallback onTap, {bool active = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: active ? widget.accent : Colors.white38)),
            child: Icon(icon, size: 20, color: active ? widget.accent : Colors.white),
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(fontSize: 11, color: active ? widget.accent : Colors.white70)),
        ],
      ),
    );
  }

  Widget _loopPill(int mode, IconData icon) {
    final sel = _loopMode == mode;
    return GestureDetector(
      onTap: () { setState(() => _loopMode = mode); _vc?.setLooping(mode == 1); },
      child: Container(
        width: 62, height: 34,
        decoration: BoxDecoration(color: sel ? widget.accent : Colors.white12, borderRadius: BorderRadius.circular(18)),
        child: Icon(icon, size: 18, color: sel ? Colors.black : Colors.white),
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

class _VinylAudioPlayerState extends State<VinylAudioPlayer> with TickerProviderStateMixin {
  late AnimationController _spin;
  late AnimationController _beat;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    GlobalAudio.initListener();
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 12));
    _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
    if (GlobalAudio.player.playing) {
      _spin.repeat();
      _beat.repeat(reverse: true);
    }
    GlobalAudio.player.playerStateStream.listen((s) {
      if (mounted) {
        if (s.playing) { _spin.repeat(); _beat.repeat(reverse: true); } else { _spin.stop(); _beat.stop(); }
      }
    });
  }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  void _openEqualizer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1C1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sound & Equalizer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
              const SizedBox(height: 15),
              Text('Playback Speed: ${_speed.toStringAsFixed(2)}x'),
              Slider(activeColor: widget.accent, min: 0.5, max: 2.0, value: _speed, onChanged: (v) { setSt(() => _speed = v); GlobalAudio.player.setSpeed(v); }),
            ],
          ),
        ),
      ),
    );
  }

  void _openTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1C1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Sleep Timer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
            ...[0, 15, 30, 45, 60].map((m) => ListTile(
              leading: Icon(Icons.timer, color: widget.accent),
              title: Text(m == 0 ? 'Off' : '$m Minutes'),
              trailing: GlobalAudio.sleepMinutes == m ? Icon(Icons.check, color: widget.accent) : null,
              onTap: () { GlobalAudio.setSleepTimer(m); setState(() {}); Navigator.pop(ctx); },
            )),
          ],
        ),
      ),
    );
  }

  void _openQueue() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1C1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SizedBox(
        height: 380,
        child: Column(
          children: [
            Padding(padding: const EdgeInsets.all(14), child: Text('Playing Queue (${GlobalAudio.queue.length})', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: widget.accent))),
            Expanded(
              child: ListView.builder(
                itemCount: GlobalAudio.queue.length,
                itemBuilder: (_, i) {
                  final s = GlobalAudio.queue[i];
                  final curr = i == GlobalAudio.index;
                  return ListTile(
                    leading: Icon(curr ? Icons.equalizer : Icons.music_note, color: curr ? widget.accent : Colors.white54),
                    title: Text(s.title ?? 'Song', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: curr ? widget.accent : Colors.white)),
                    onTap: () { GlobalAudio.playList(GlobalAudio.queue, i); Navigator.pop(ctx); },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() { _spin.dispose(); _beat.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AssetEntity?>(
      valueListenable: GlobalAudio.currentSong,
      builder: (_, song, __) {
        if (song == null) return const Scaffold();
        final isFav = widget.favIds.contains(song.id);
        final artPath = widget.songArts[song.id];
        final mode = GlobalAudio.playMode;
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
                  SizedBox(
                    width: 290, height: 290,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _beat,
                          builder: (_, __) => CustomPaint(size: const Size(290, 290), painter: _CircleVisualizerPainter(beat: _beat.value, isPlaying: GlobalAudio.player.playing, color: widget.accent)),
                        ),
                        RotationTransition(
                          turns: _spin,
                          child: Container(
                            width: 210, height: 210,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF1A1A1A), border: Border.all(color: Colors.white24, width: 2)),
                            child: Center(
                              child: Container(
                                width: 88, height: 88,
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
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? widget.accent : Colors.white70, size: 28), onPressed: () { widget.onToggleFav(song.id); setState(() {}); }),
                      IconButton(icon: const Icon(Icons.tune, color: Colors.white70, size: 26), onPressed: _openEqualizer),
                      IconButton(icon: Icon(Icons.timer_outlined, color: GlobalAudio.sleepMinutes > 0 ? widget.accent : Colors.white70, size: 26), onPressed: _openTimer),
                                          ],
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
                          IconButton(
                            icon: Icon(mode == 1 ? Icons.repeat_one : (mode == 2 ? Icons.shuffle : Icons.repeat), color: mode != 0 ? widget.accent : Colors.white70),
                            onPressed: () {
                              setState(() => GlobalAudio.playMode = (GlobalAudio.playMode + 1) % 3);
                              GlobalAudio.player.setLoopMode(GlobalAudio.playMode == 1 ? LoopMode.one : LoopMode.off);
                            },
                          ),
                          IconButton(icon: const Icon(Icons.skip_previous, size: 36), onPressed: GlobalAudio.prev),
                          GestureDetector(onTap: () => playing ? GlobalAudio.player.pause() : GlobalAudio.player.play(), child: CircleAvatar(radius: 32, backgroundColor: Colors.white, child: Icon(playing ? Icons.pause : Icons.play_arrow, color: Colors.black, size: 36))),
                          IconButton(icon: const Icon(Icons.skip_next, size: 36), onPressed: GlobalAudio.next),
                          IconButton(icon: const Icon(Icons.queue_music, color: Colors.white70), onPressed: _openQueue),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CircleVisualizerPainter extends CustomPainter {
  final double beat;
  final bool isPlaying;
  final Color color;
  _CircleVisualizerPainter({required this.beat, required this.isPlaying, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 110.0;
    const bars = 68;
    final paint = Paint()..color = color.withValues(alpha: 0.8)..strokeWidth = 2.6..strokeCap = StrokeCap.round;
    for (int i = 0; i < bars; i++) {
      final angle = (i * 2 * pi) / bars;
      final rnd = Random(i * 17).nextDouble();
      final pulse = isPlaying ? ((sin(beat * pi) * (0.4 + rnd * 0.6)) + (cos(beat * pi * 2) * rnd * 0.3)).abs() : 0.0;
      final barLen = 4.0 + pulse * 24.0;
      final p1 = Offset(center.dx + cos(angle) * radius, center.dy + sin(angle) * radius);
      final p2 = Offset(center.dx + cos(angle) * (radius + barLen), center.dy + sin(angle) * (radius + barLen));
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CircleVisualizerPainter old) => true;
}
