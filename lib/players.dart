import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:volume_controller/volume_controller.dart';

class GlobalAudio {
  static String? wallPath;
  static double opacity = 0.55;
  static double blur = 0.0;
  static final ja.AudioPlayer player = ja.AudioPlayer();
  static final ValueNotifier<AssetEntity?> currentSong = ValueNotifier<AssetEntity?>(null);
  static List<AssetEntity> queue = [];
  static int index = 0;
  static int playMode = 0;
  static int sleepMode = 0;
  static Timer? _sleepTimer;
  static bool eqEnabled = false;
  static List<double> eqBands = [0.0, 0.0, 0.0, 0.0, 0.0];
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final p = await SharedPreferences.getInstance();
    playMode = p.getInt('audio_play_mode') ?? 0;
    eqEnabled = p.getBool('eq_enabled') ?? false;
    final savedBands = p.getStringList('eq_bands');
    if (savedBands != null && savedBands.length == 5) {
      eqBands = savedBands.map((e) => double.tryParse(e) ?? 0.0).toList();
    }
    await player.setLoopMode(playMode == 1 ? ja.LoopMode.one : ja.LoopMode.all);
    await player.setShuffleModeEnabled(playMode == 2);

    player.currentIndexStream.listen((idx) {
      if (idx != null && idx >= 0 && idx < queue.length) {
        index = idx;
        currentSong.value = queue[idx];
      }
    });
  }

   static Future<void> savePlayMode() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('audio_play_mode', playMode);
  }

  static Future<void> loadSavedSettings() async {
    final p = await SharedPreferences.getInstance();

    final wp = p.getString('wall');
    wallPath = (wp != null && File(wp).existsSync()) ? wp : null;

    opacity = p.getDouble('opacity') ?? 0.55;
    blur = p.getDouble('blur') ?? 0.0;
  } 

  static Future<void> applyEqualizer() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('eq_enabled', eqEnabled);
    await p.setStringList('eq_bands', eqBands.map((e) => e.toString()).toList());
  }

  static void setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    sleepMode = minutes;
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        player.pause();
        sleepMode = 0;
      });
    }
  }

  static Future<void> playPlaylist(List<AssetEntity> list, int startIndex) async {
    await init();
    if (list.isEmpty) return;
    queue = List<AssetEntity>.from(list);
    index = startIndex.clamp(0, queue.length - 1);
    currentSong.value = queue[index];

    final sources = <ja.AudioSource>[];
    for (final item in queue) {
      final f = await item.originFile ?? await item.file;
      if (f != null) {
        sources.add(
          ja.AudioSource.uri(
            Uri.file(f.path),
            tag: MediaItem(
              id: item.id,
              album: 'PLAYit Music',
              title: item.title ?? f.path.split('/').last,
              artist: 'Local Audio',
            ),
          ),
        );
      }
    }
    if (sources.isEmpty) return;
    final playlistSource = ja.ConcatenatingAudioSource(children: sources);
    await player.setAudioSource(playlistSource, initialIndex: index);
    await player.play();
  }

  static Future<void> next() async {
    if (player.hasNext) {
      await player.seekToNext();
    } else if (queue.isNotEmpty) {
      await player.seek(Duration.zero, index: 0);
    }
  }

  static Future<void> prev() async {
    if (player.position.inSeconds > 3) {
      await player.seek(Duration.zero);
    } else if (player.hasPrevious) {
      await player.seekToPrevious();
    } else if (queue.isNotEmpty) {
      await player.seek(Duration.zero, index: queue.length - 1);
    }
  }
}

class SwipeVideoPlayer extends StatefulWidget {
  final List<AssetEntity> videos;
  final int initialIndex;
  final File? file;
  final String? title;
  final Color accent;
  final Set<String> favIds;
  final Function(String)? onToggleFav;
  final Map<String, String> songArts;

  const SwipeVideoPlayer({
    super.key,
    this.videos = const [],
    this.initialIndex = 0,
    this.file,
    this.title,
    required this.accent,
    this.favIds = const {},
    this.onToggleFav,
    this.songArts = const {},
  });

  @override
  State<SwipeVideoPlayer> createState() => _SwipeVideoPlayerState();
}

class _SwipeVideoPlayerState extends State<SwipeVideoPlayer> {
  late final Player _player;
  late final VideoController _videoCtrl;
  final GlobalKey _videoRepaintKey = GlobalKey();
  int _idx = 0;
  String _title = '';
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  bool _playing = true;
  bool _isSeeking = false;
  bool _showControls = true;
  bool _isLocked = false;
  bool _isLandscape = false;
  bool _isMuted = false;
  bool _bgPlay = false;
  double _speed = 1.0;
  BoxFit _fit = BoxFit.contain;
  String _subtitleText = '';
  String? _gestureText;
  IconData? _gestureIcon;
  String? _toastMsg;
  double _brightness = 0.5;
  double _volume = 0.5;
  Timer? _hideTimer;
  Timer? _toastTimer;
  final List<StreamSubscription> _subsList = [];

  @override
  void initState() {
    super.initState();
    _idx = widget.initialIndex;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _player = Player();
    _videoCtrl = VideoController(_player);
    _initDeviceHardware();

    _subsList.add(_player.stream.position.listen((p) {
      if (!_isSeeking && mounted) setState(() => _pos = p);
    }));
    _subsList.add(_player.stream.duration.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
    _subsList.add(_player.stream.playing.listen((pl) {
      if (mounted) setState(() => _playing = pl);
    }));
    _subsList.add(_player.stream.subtitle.listen((lines) {
      if (mounted) setState(() => _subtitleText = lines.join('\n').trim());
    }));
    _subsList.add(_player.stream.completed.listen((done) {
      if (done && widget.videos.isNotEmpty && _idx + 1 < widget.videos.length) {
        _loadVideo(_idx + 1);
      }
    }));

    _loadVideo(_idx);
    _setControlsVisible(true);
  }

  void _setControlsVisible(bool visible) {
    _hideTimer?.cancel();
    setState(() => _showControls = visible);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (visible && !_isLocked) {
      _hideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _playing) {
          setState(() => _showControls = false);
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        }
      });
    }
  }

  Future<void> _initDeviceHardware() async {
    try {
      _brightness = await ScreenBrightness().application;
    } catch (_) {}
    try {
      VolumeController.instance.showSystemUI = false;
      _volume = await VolumeController.instance.getVolume();
    } catch (_) {}
  }

  Future<void> _loadVideo(int i) async {
    File? f = widget.file;
    if (widget.videos.isNotEmpty) {
      f = await widget.videos[i].originFile ?? await widget.videos[i].file;
    }
    if (f == null) return;
    if (GlobalAudio.player.playing) {
      await GlobalAudio.player.pause();
    }
    setState(() {
      _idx = i;
      _title = widget.videos.isNotEmpty
          ? (widget.videos[i].title ?? widget.title ?? f!.path.split('/').last)
          : (widget.title ?? f!.path.split('/').last);
      _pos = Duration.zero;
      _dur = Duration.zero;
      _subtitleText = '';
    });
    await _player.open(Media(f.path), play: true);
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMsg = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastMsg = null);
    });
  }

  Future<void> _captureFrame() async {
  if (_isCapturing || !mounted) return;

  _isCapturing = true;
  ui.Image? image;

  try {
    final boundary = _videoRepaintKey.currentContext
        ?.findRenderObject() as RenderRepaintBoundary?;

    if (boundary == null || !boundary.attached) return;

    image = await boundary.toImage(pixelRatio: 1.0);

    final byteData = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );

    if (byteData == null) return;

    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );

    final dir = Directory(
      '/storage/emulated/0/Pictures/PLAYit_Captures',
    );

    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final file = File(
      '${dir.path}/Capture_${DateTime.now().millisecondsSinceEpoch}.png',
    );

    await file.writeAsBytes(bytes, flush: false);

    if (mounted) {
      _showToast('Saved to PLAYit');
    }
  } catch (_) {
    if (mounted) {
      _showToast('Screenshot failed');
    }
  } finally {
    image?.dispose();
    _isCapturing = false;
  }
  }
  

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    for (final s in _subsList) {
      s.cancel();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    if (!_bgPlay) {
      _player.dispose();
    }
    super.dispose();
  }

  void _openTracksSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1E15),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) {
        final audios = _player.state.tracks.audio;
        final subs = _player.state.tracks.subtitle;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Audio & Subtitles', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              if (audios.isNotEmpty) ...[
                const Text('Audio Tracks', style: TextStyle(color: Colors.white70)),
                ...audios.map((a) => ListTile(
                      dense: true,
                      title: Text(a.title ?? a.language ?? a.id),
                      trailing: _player.state.track.audio.id == a.id ? Icon(Icons.check, color: widget.accent) : null,
                      onTap: () {
                        _player.setAudioTrack(a);
                        Navigator.pop(context);
                      },
                    )),
              ],
              if (subs.isNotEmpty) ...[
                const Text('Subtitles', style: TextStyle(color: Colors.white70)),
                ...subs.map((s) => ListTile(
                      dense: true,
                      title: Text(s.title ?? s.language ?? s.id),
                      trailing: _player.state.track.subtitle.id == s.id ? Icon(Icons.check, color: widget.accent) : null,
                      onTap: () {
                        _player.setSubtitleTrack(s);
                        Navigator.pop(context);
                      },
                    )),
              ],
            ],
          ),
        );
      },
    );
  }

  void _openSpeedSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1E15),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 10,
          children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((sp) {
            final sel = _speed == sp;
            return ChoiceChip(
              label: Text('${sp}x'),
              selected: sel,
              selectedColor: widget.accent,
              onSelected: (_) {
                setState(() => _speed = sp);
                _player.setRate(sp);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = max(1, _dur.inMilliseconds).toDouble();
    final valMs = _pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_isLocked) return;
          _setControlsVisible(!_showControls);
        },
        onDoubleTapDown: (d) {
          if (_isLocked) return;
          final w = MediaQuery.of(context).size.width;
          if (d.localPosition.dx < w * 0.4) {
            final target = _pos - const Duration(seconds: 10);
            _player.seek(target < Duration.zero ? Duration.zero : target);
            _showToast('-10s');
          } else if (d.localPosition.dx > w * 0.6) {
            final target = _pos + const Duration(seconds: 10);
            _player.seek(target > _dur ? _dur : target);
            _showToast('+10s');
          } else {
            _playing ? _player.pause() : _player.play();
          }
        },
        onVerticalDragUpdate: (d) async {
          if (_isLocked) return;
          final w = MediaQuery.of(context).size.width;
          final delta = -d.delta.dy / 220;
          if (d.localPosition.dx < w * 0.5) {
            _brightness = (_brightness + delta).clamp(0.0, 1.0);
            try {
              await ScreenBrightness().setApplicationScreenBrightness(_brightness);
            } catch (_) {}
            setState(() {
              _gestureIcon = Icons.brightness_6_rounded;
              _gestureText = '${(_brightness * 100).round()}%';
            });
          } else {
            _volume = (_volume + delta).clamp(0.0, 1.0);
            try {
              VolumeController.instance.setVolume(_volume);
            } catch (_) {}
            setState(() {
              _gestureIcon = Icons.volume_up_rounded;
              _gestureText = '${(_volume * 100).round()}%';
            });
          }
        },
        onVerticalDragEnd: (_) => setState(() => _gestureText = null),
        child: Stack(
          alignment: Alignment.center,
          children: [
            RepaintBoundary(
              key: _videoRepaintKey,
              child: Center(
                child: Video(
                  controller: _videoCtrl,
                  fit: _fit,
                  controls: NoVideoControls,
                ),
              ),
            ),
            if (_subtitleText.isNotEmpty)
              Positioned(
                bottom: _showControls ? 95 : 28,
                left: 20,
                right: 20,
                child: Text(
                  _subtitleText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    color: Colors.white,
                    backgroundColor: Colors.black54,
                  ),
                ),
              ),
            if (_gestureText != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_gestureIcon, color: widget.accent),
                    const SizedBox(width: 8),
                    Text(_gestureText!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            if (_toastMsg != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                child: Text(_toastMsg!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            if (_isLocked)
              Positioned(
                left: 16,
                top: 40,
                child: IconButton(
                  icon: Icon(Icons.lock_rounded, color: widget.accent, size: 30),
                  onPressed: () {
                    setState(() => _isLocked = false);
                    _setControlsVisible(true);
                  },
                ),
              ),
            if (_showControls && !_isLocked) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.subtitles_rounded, color: Colors.white),
                        onPressed: _openTracksSheet,
                      ),
                      IconButton(
                        icon: Icon(Icons.headphones_rounded, color: _bgPlay ? widget.accent : Colors.white),
                        onPressed: () {
                          setState(() => _bgPlay = !_bgPlay);
                          _showToast(_bgPlay ? 'Background Play ON' : 'Background Play OFF');
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(_isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
                      onPressed: () {
                        setState(() => _isMuted = !_isMuted);
                        _player.setVolume(_isMuted ? 0 : 100);
                        _setControlsVisible(true);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.lock_open_rounded, color: Colors.white),
                      onPressed: () {
                        setState(() {
                          _isLocked = true;
                          _showControls = false;
                        });
                        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.screen_rotation_rounded, color: Colors.white),
                      onPressed: () {
                        setState(() => _isLandscape = !_isLandscape);
                        SystemChrome.setPreferredOrientations(
                          _isLandscape
                              ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
                              : [DeviceOrientation.portraitUp],
                        );
                        _setControlsVisible(true);
                      },
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.content_cut_rounded, color: Colors.white),
                      onPressed: _captureFrame,
                    ),
                    IconButton(
                      icon: const Icon(Icons.aspect_ratio_rounded, color: Colors.white),
                      onPressed: () {
                        setState(() {
                          _fit = _fit == BoxFit.contain ? BoxFit.cover : BoxFit.contain;
                        });
                        _showToast(_fit == BoxFit.cover ? 'Zoom Fill' : 'Fit Screen');
                        _setControlsVisible(true);
                      },
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(_fmt(_pos), style: const TextStyle(fontSize: 12)),
                          Expanded(
                            child: Slider(
                              activeColor: widget.accent,
                              inactiveColor: Colors.white24,
                              min: 0,
                              max: maxMs,
                              value: valMs,
                              onChangeStart: (_) => setState(() => _isSeeking = true),
                              onChanged: (v) => setState(() => _pos = Duration(milliseconds: v.toInt())),
                              onChangeEnd: (v) {
                                _player.seek(Duration(milliseconds: v.toInt()));
                                setState(() => _isSeeking = false);
                                _setControlsVisible(true);
                              },
                            ),
                          ),
                          Text(_fmt(_dur), style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 32, color: Colors.white),
                                onPressed: () {
                                  _playing ? _player.pause() : _player.play();
                                  _setControlsVisible(true);
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                                onPressed: _idx > 0 ? () => _loadVideo(_idx - 1) : null,
                              ),
                              IconButton(
                                icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                                onPressed: _idx + 1 < widget.videos.length ? () => _loadVideo(_idx + 1) : null,
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: _openSpeedSheet,
                            child: Text('Speed ${_speed}x', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
}

class VinylAudioPlayer extends StatefulWidget {
  final Color accent;
  final String? wall;
  final double opacity;
  final double blur;
  final VoidCallback? onFavChanged;
  final Set<String> favIds;
  final Function(String)? onToggleFav;
  final Map<String, String> songArts;

  const VinylAudioPlayer({
    super.key,
    required this.accent,
    this.wall,
    required this.opacity,
    required this.blur,
    this.onFavChanged,
    this.favIds = const {},
    this.onToggleFav,
    this.songArts = const {},
  });

  @override
  State<VinylAudioPlayer> createState() => _VinylAudioPlayerState();
}

class _VinylAudioPlayerState extends State<VinylAudioPlayer> with TickerProviderStateMixin {
  late AnimationController _spin;
  late AnimationController _vizCtrl;
  Set<String> _favs = {};
  Map<String, String> _songArts = {};
  String? _toastMsg;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _favs = Set<String>.from(widget.favIds);
    _songArts = Map<String, String>.from(widget.songArts);
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();
    _vizCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    final f = p.getStringList('fav_ids') ?? [];
    final keys = p.getStringList('art_keys') ?? [];
    final m = <String, String>{};
    for (final k in keys) {
      final path = p.getString('art_$k');
      if (path != null) m[k] = path;
    }
    if (mounted) {
      setState(() {
        _favs.addAll(f);
        _songArts.addAll(m);
      });
    }
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMsg = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastMsg = null);
    });
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _openEqualizer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1E15),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Equalizer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Switch(
                    value: GlobalAudio.eqEnabled,
                    activeColor: widget.accent,
                    onChanged: (v) async {
                      setModal(() => GlobalAudio.eqEnabled = v);
                      await GlobalAudio.applyEqualizer();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...List.generate(5, (i) {
                const labels = ['60Hz', '230Hz', '910Hz', '3.6kHz', '14kHz'];
                return Row(
                  children: [
                    SizedBox(width: 52, child: Text(labels[i], style: const TextStyle(fontSize: 12))),
                    Expanded(
                      child: Slider(
                        min: -10,
                        max: 10,
                        activeColor: widget.accent,
                        value: GlobalAudio.eqBands[i],
                        onChanged: (v) async {
                          setModal(() => GlobalAudio.eqBands[i] = v);
                          await GlobalAudio.applyEqualizer();
                        },
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _openSleepTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1E15),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 10,
          children: [0, 15, 30, 45, 60].map((m) {
            return ChoiceChip(
              label: Text(m == 0 ? 'Off' : '$m min'),
              selected: GlobalAudio.sleepMode == m,
              selectedColor: widget.accent,
              onSelected: (_) {
                GlobalAudio.setSleepTimer(m);
                Navigator.pop(context);
                _showToast(m == 0 ? 'Sleep Timer Off' : 'Sleep Timer: $m min');
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _spin.dispose();
    _vizCtrl.dispose();
    _toastTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AssetEntity?>(
      valueListenable: GlobalAudio.currentSong,
      builder: (_, song, __) {
        if (song == null) return const Scaffold(backgroundColor: Colors.black);
        final isFav = _favs.contains(song.id);
        final artPath = _songArts[song.id];

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF141810),
            image: widget.wall != null ? DecorationImage(image: FileImage(File(widget.wall!)), fit: BoxFit.cover) : null,
          ),
          child: ui.BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
            child: Scaffold(
              backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.opacity : 0.0),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                centerTitle: true,
                title: Text(song.title ?? 'Unknown Track', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              body: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Spacer(flex: 2),
                        SizedBox(
                          width: 280,
                          height: 280,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              RepaintBoundary(
                                child: AnimatedBuilder(
                                  animation: _vizCtrl,
                                  builder: (_, __) => CustomPaint(
                                    size: const Size(280, 280),
                                    painter: _CircleVisualizerPainter(
                                      phase: _vizCtrl.value,
                                      isPlaying: GlobalAudio.player.playing,
                                      color: widget.accent,
                                    ),
                                  ),
                                ),
                              ),
                              RotationTransition(
                                turns: _spin,
                                child: Container(
                                  width: 205,
                                  height: 205,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black,
                                    border: Border.all(color: Colors.white24, width: 4),
                                    boxShadow: [BoxShadow(color: widget.accent.withValues(alpha: 0.35), blurRadius: 24)],
                                  ),
                                  child: Center(
                                    child: Container(
                                      width: 132,
                                      height: 132,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        image: artPath != null && File(artPath).existsSync()
                                            ? DecorationImage(image: FileImage(File(artPath)), fit: BoxFit.cover)
                                            : null,
                                        gradient: artPath == null
                                            ? LinearGradient(colors: [widget.accent, widget.accent.withValues(alpha: 0.4)])
                                            : null,
                                      ),
                                      child: artPath == null ? const Icon(Icons.music_note, size: 46, color: Colors.black) : null,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(flex: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              icon: Icon(isFav ? Icons.star_rounded : Icons.star_border_rounded, color: isFav ? widget.accent : Colors.white70, size: 28),
                              onPressed: () async {
                                final p = await SharedPreferences.getInstance();
                                setState(() {
                                  if (isFav) {
                                    _favs.remove(song.id);
                                  } else {
                                    _favs.add(song.id);
                                  }
                                });
                                await p.setStringList('fav_ids', _favs.toList());
                                widget.onFavChanged?.call();
                                widget.onToggleFav?.call(song.id);
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.tune_rounded, color: Colors.white70, size: 26),
                              onPressed: _openEqualizer,
                            ),
                            IconButton(
                              icon: Icon(Icons.timer_outlined, color: GlobalAudio.sleepMode > 0 ? widget.accent : Colors.white70, size: 26),
                              onPressed: _openSleepTimer,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<Duration>(
                          stream: GlobalAudio.player.positionStream,
                          builder: (_, snap) {
                            final pos = snap.data ?? Duration.zero;
                            final rawDur = GlobalAudio.player.duration;
                            final fallbackDur = Duration(seconds: song.duration > 0 ? song.duration : 1);
                            final dur = (rawDur != null && rawDur.inSeconds > 1) ? rawDur : fallbackDur;
                            final maxMs = max(1, dur.inMilliseconds).toDouble();
                            final valMs = pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();
                            return Column(
                              children: [
                                Slider(
                                  activeColor: widget.accent,
                                  inactiveColor: Colors.white24,
                                  min: 0,
                                  max: maxMs,
                                  value: valMs,
                                  onChanged: (v) => GlobalAudio.player.seek(Duration(milliseconds: v.toInt())),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(_fmt(pos), style: const TextStyle(fontSize: 12, color: Colors.white70)),
                                      Text(_fmt(dur), style: const TextStyle(fontSize: 12, color: Colors.white70)),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              icon: Icon(
                                GlobalAudio.playMode == 1
                                    ? Icons.repeat_one_rounded
                                    : GlobalAudio.playMode == 2
                                        ? Icons.shuffle_rounded
                                        : Icons.repeat_rounded,
                                color: GlobalAudio.playMode != 0 ? widget.accent : Colors.white54,
                              ),
                              onPressed: () async {
                                GlobalAudio.playMode = (GlobalAudio.playMode + 1) % 3;
                                await GlobalAudio.player.setLoopMode(
                                  GlobalAudio.playMode == 1 ? ja.LoopMode.one : ja.LoopMode.all,
                                );
                                await GlobalAudio.player.setShuffleModeEnabled(GlobalAudio.playMode == 2);
                                await GlobalAudio.savePlayMode();
                                if (mounted) setState(() {});
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_previous_rounded, size: 38, color: Colors.white),
                              onPressed: GlobalAudio.prev,
                            ),
                            StreamBuilder<ja.PlayerState>(
                              stream: GlobalAudio.player.playerStateStream,
                              builder: (_, snap) {
                                final playing = snap.data?.playing ?? false;
                                return GestureDetector(
                                  onTap: () => playing ? GlobalAudio.player.pause() : GlobalAudio.player.play(),
                                  child: CircleAvatar(
                                    radius: 32,
                                    backgroundColor: widget.accent,
                                    child: Icon(
                                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                      size: 38,
                                      color: Colors.black,
                                    ),
                                  ),
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_next_rounded, size: 38, color: Colors.white),
                              onPressed: GlobalAudio.next,
                            ),
                            IconButton(
                              icon: const Icon(Icons.queue_music_rounded, color: Colors.white54),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                  if (_toastMsg != null)
                    Positioned(
                      top: 20,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                        child: Text(_toastMsg!, style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold)),
                      ),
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
  final double phase;
  final bool isPlaying;
  final Color color;

  _CircleVisualizerPainter({required this.phase, required this.isPlaying, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const innerR = 108.0;
    const bars = 64;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.78)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < bars; i++) {
      final angle = (i / bars) * 2 * pi;
      final wave = isPlaying
          ? (sin(angle * 3 + phase * 2 * pi) * 0.5 + 0.5) * 14.0 +
              (cos(angle * 5 - phase * 4 * pi) * 0.5 + 0.5) * 6.0
          : 3.0;
      final p1 = Offset(center.dx + cos(angle) * innerR, center.dy + sin(angle) * innerR);
      final p2 = Offset(center.dx + cos(angle) * (innerR + wave), center.dy + sin(angle) * (innerR + wave));
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CircleVisualizerPainter old) =>
      old.phase != phase || old.isPlaying != isPlaying || old.color != color;
}
