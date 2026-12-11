import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';


class GlobalAudio {
  static final ja.AudioPlayer player = ja.AudioPlayer();
  static final ValueNotifier<AssetEntity?> currentSong = ValueNotifier<AssetEntity?>(null);
  static List<AssetEntity> queue = [];
  static int index = 0;
  static int playMode = 0; // 0: loop all, 1: loop one, 2: shuffle
  static String? wallPath;
  static double opacity = 0.55;
  static double blur = 0.0;
  static bool eqEnabled = false;
  static List<double> eqBands = [0.0, 0.0, 0.0, 0.0, 0.0];
  static Timer? sleepTimer;
  static int sleepMode = 0;
  static final ValueNotifier<int> sleepRemainingSec = ValueNotifier<int>(0);
  static bool _listenerAttached = false;

  static void initListener() {
    if (_listenerAttached) return;
    _listenerAttached = true;
    player.currentIndexStream.listen((idx) {
      if (idx != null && idx >= 0 && idx < queue.length) {
        index = idx;
        currentSong.value = queue[idx];
      }
    });
    player.processingStateStream.listen((state) {
      if (state == ja.ProcessingState.completed && playMode == 0) {
        next();
      }
    });
  }

  static Future<void> loadSavedSettings() async {
    final p = await SharedPreferences.getInstance();
    playMode = p.getInt('aud_play_mode') ?? 0;
    eqEnabled = p.getBool('eq_enabled') ?? false;
    final rawBands = p.getStringList('eq_bands');
    if (rawBands != null && rawBands.length == 5) {
      eqBands = rawBands.map((e) => double.tryParse(e) ?? 0.0).toList();
    }
  }

  static Future<void> savePlayMode() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('aud_play_mode', playMode);
  }

  static Future<void> applyEqualizer() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('eq_enabled', eqEnabled);
    await p.setStringList('eq_bands', eqBands.map((e) => e.toString()).toList());
  }

  static Future<void> playList(List<AssetEntity> list, int idx) async {
    if (list.isEmpty || idx < 0 || idx >= list.length) return;
    initListener();
    queue = list;
    index = idx;
    final song = list[idx];
    currentSong.value = song;
    final f = await song.originFile ?? await song.file;
    if (f == null) return;

    final p = await SharedPreferences.getInstance();
    Uri? defaultArtUri;
    if (wallPath != null && File(wallPath!).existsSync()) {
      defaultArtUri = Uri.file(wallPath!);
    }

    final sources = <ja.AudioSource>[];
    int validInitialIdx = 0;
    for (int i = 0; i < list.length; i++) {
      final s = list[i];
      final sf = (i == idx) ? f : (await s.originFile ?? await s.file);
      if (sf != null) {
        if (i == idx) validInitialIdx = sources.length;
        final customArt = p.getString('art_${s.id}');
        final itemArt = (customArt != null && File(customArt).existsSync())
            ? Uri.file(customArt)
            : defaultArtUri;
        sources.add(
          ja.AudioSource.uri(
            Uri.file(sf.path),
            tag: MediaItem(
              id: s.id,
              album: 'PLAYit Pro',
              title: s.title ?? 'Unknown Track',
              artist: 'PLAYit Pro',
              duration: s.duration > 0 ? Duration(seconds: s.duration) : null,
              artUri: itemArt,
            ),
          ),
        );
      }
    }
    if (sources.isEmpty) return;
    await player.setAudioSource(
      ja.ConcatenatingAudioSource(children: sources),
      initialIndex: validInitialIdx,
    );
    await player.setLoopMode(playMode == 1 ? ja.LoopMode.one : ja.LoopMode.all);
    await player.setShuffleModeEnabled(playMode == 2);
    await applyEqualizer();
    await player.play();
  }

  static Future<void> stopAndClose() async {
    sleepTimer?.cancel();
    sleepMode = 0;
    sleepRemainingSec.value = 0;
    await player.stop();
    currentSong.value = null;
  }

  static void next() {
    if (queue.isEmpty) return;
    if (player.hasNext) {
      player.seekToNext();
    } else if (playMode == 2) {
      playList(queue, Random().nextInt(queue.length));
    } else {
      playList(queue, (index + 1) % queue.length);
    }
  }

  static void prev() {
    if (queue.isEmpty) return;
    if (player.hasPrevious) {
      player.seekToPrevious();
    } else {
      playList(queue, (index - 1 + queue.length) % queue.length);
    }
  }

  static void setSleepTimer(int mins) {
    sleepTimer?.cancel();
    sleepMode = mins;
    if (mins > 0) {
      sleepRemainingSec.value = mins * 60;
      sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (sleepRemainingSec.value <= 1) {
          t.cancel();
          player.pause();
          sleepMode = 0;
          sleepRemainingSec.value = 0;
        } else {
          sleepRemainingSec.value--;
        }
      });
    } else {
      sleepRemainingSec.value = 0;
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
  late Player _player;
  late VideoController _videoCtrl;
  late int _idx;
  bool _showControls = true;
  bool _isLocked = false;
  bool _isLandscape = false;
  bool _playing = true;
  bool _isSeeking = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  double _speed = 1.0;
  BoxFit _fit = BoxFit.contain;
  int _loopMode = 2; // 0: shuffle, 1: loop one, 2: next
  bool _bgPlay = false;
  double _brightness = 0.5;
  double _volume = 0.5;
  String? _gestureText;
  IconData? _gestureIcon;
  String? _toastMsg;
  Timer? _hideTimer;
  Timer? _toastTimer;
  Timer? _vidSleepTimer;
  int _vidSleepMode = 0;
  final List<StreamSubscription> _subsList = [];
  List<Map<String, dynamic>> _subs = [];
  String _subtitleText = '';
  String _title = '';

  @override
  void initState() {
    super.initState();
    _idx = widget.initialIndex;
    _player = Player();
    if (_player.platform is NativePlayer) {
      (_player.platform as NativePlayer).setProperty('hwdec', 'auto-copy');
      (_player.platform as NativePlayer).setProperty('vd-lavc-dr', 'no');
      (_player.platform as NativePlayer).setProperty('demuxer-max-bytes', '67108864');
    }
    _videoCtrl = VideoController(_player);
    _attachPlayerStreams();
    _initDeviceHardware();
    _loadVideo(_idx);
    _setControlsVisible(true);
  }

  void _setControlsVisible(bool visible) {
    _hideTimer?.cancel();
    setState(() => _showControls = visible);
    if (visible) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _playing && !_isSeeking) {
          _setControlsVisible(false);
        }
      });
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

    void _attachPlayerStreams() {
    _subsList.add(_player.stream.position.listen((p) {
      if (!mounted) return;
      if (!_isSeeking) _pos = p;
      if (_subs.isNotEmpty) {
        final ms = p.inMilliseconds;
        String? found;
        for (final s in _subs) {
          if (ms >= s['start'] && ms <= s['end']) {
            found = s['text'];
            break;
          }
        }
        if (found != _subtitleText) {
          setState(() => _subtitleText = found ?? '');
          return;
        }
      }
      setState(() {});
    }));
    _subsList.add(_player.stream.duration.listen((d) {
      if (mounted && d > Duration.zero) setState(() => _dur = d);
    }));
    _subsList.add(_player.stream.playing.listen((pl) {
      if (mounted) setState(() => _playing = pl);
    }));
    _subsList.add(_player.stream.tracks.listen((_) {
      if (mounted) setState(() {});
    }));
    _subsList.add(_player.stream.track.listen((_) {
      if (mounted) setState(() {});
    }));
    _subsList.add(_player.stream.error.listen((err) {
      if (mounted && err.isNotEmpty) {
        _showToast('Playback error: $err');
      }
    }));
    _subsList.add(_player.stream.width.listen((w) {
      final h = _player.state.height ?? 0;
      if (w != null && w > 0 && h > 0) {
        final horiz = w >= h;
        if (_isLandscape != horiz) {
          _isLandscape = horiz;
          SystemChrome.setPreferredOrientations(
            horiz
                ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
                : [DeviceOrientation.portraitUp],
          );
        }
      }
    }));
      
    _subsList.add(_player.stream.completed.listen((done) {
      if (!done || !mounted) return;
      if (_vidSleepMode == -1) {
        _player.pause();
        setState(() {
          _vidSleepMode = 0;
          _vidSleepTimer?.cancel();
        });
        return;
      }
      if (_loopMode == 1) {
        _player.seek(Duration.zero);
        _player.play();
} else if (widget.videos.isNotEmpty) {
  if (_loopMode == 0) {
    _loadVideo(Random().nextInt(widget.videos.length));
  } else if (_loopMode == 2 && _idx + 1 < widget.videos.length) {
    _loadVideo(_idx + 1);
  }
      }
      
    }));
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
      _subs.clear();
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

  bool _capturingFrame = false;

Future<void> _captureFrame() async {
  if (_capturingFrame) return;
  _capturingFrame = true;
  try {
    final Uint8List? bytes = await _player.screenshot(format: 'image/jpeg');
    if (bytes == null || bytes.isEmpty) {
      _showToast('Capture failed');
      return;
    }
    final dir = Directory('/storage/emulated/0/Pictures/PLAYit_Captures');
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/Capture_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await file.writeAsBytes(bytes, flush: false);
    _showToast('Frame captured!');
  } catch (_) {
    _showToast('Capture failed');
  } finally {
    _capturingFrame = false;
  }
}
  

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _vidSleepTimer?.cancel();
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
            Center(
              child: Video(
                controller: _videoCtrl,
                fit: _fit,
                controls: NoVideoControls,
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
              Positioned(
                top: 72,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                  child: Text(_toastMsg!, style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold)),
                ),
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
                  padding: const EdgeInsets.fromLTRB(8, 28, 8, 8),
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
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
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
                                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                                onPressed: _idx > 0 ? () => _loadVideo(_idx - 1) : null,
                              ),
IconButton(
  icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 32, color: Colors.white),
  onPressed: () {
    _playing ? _player.pause() : _player.play();
    _setControlsVisible(true);
  },
),
IconButton(
  icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
  onPressed: _idx + 1 < widget.videos.length ? () => _loadVideo(_idx + 1) : null,
),
                              
                            ],
                          ),
                          TextButton(
                            onPressed: _openSpeedSheet,
                            child: Text('${_speed}x', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
        _favs = f.toSet();
        _songArts = m;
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
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
              child: Scaffold(
                backgroundColor: Colors.black.withValues(alpha: widget.wall != null ? widget.opacity : 0.0),
                appBar: AppBar(
                  backgroundColor: Colors.transparent,
                  title: Text(song.title ?? 'Unknown Track', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                body: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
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
                          const SizedBox(height: 6),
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
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  icon: Icon(Icons.shuffle_rounded, color: GlobalAudio.playMode == 2 ? widget.accent : Colors.white54),
                                  onPressed: () async {
                                    GlobalAudio.playMode = GlobalAudio.playMode == 2 ? 0 : 2;
                                    await GlobalAudio.player.setShuffleModeEnabled(GlobalAudio.playMode == 2);
                                    await GlobalAudio.savePlayMode();
                                    if (mounted) setState(() {});
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.skip_previous_rounded, size: 36, color: Colors.white),
                                  onPressed: GlobalAudio.prev,
                                ),
                                StreamBuilder<ja.PlayerState>(
                                  stream: GlobalAudio.player.playerStateStream,
                                  builder: (_, snap) {
                                    final playing = snap.data?.playing ?? false;
                                    return GestureDetector(
                                      onTap: () => playing ? GlobalAudio.player.pause() : GlobalAudio.player.play(),
                                      child: CircleAvatar(
                                        radius: 30,
                                        backgroundColor: widget.accent,
                                        child: Icon(
                                          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                          size: 36,
                                          color: Colors.black,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.skip_next_rounded, size: 36, color: Colors.white),
                                  onPressed: GlobalAudio.next,
                                ),
                                IconButton(
                                  icon: Icon(
                                    GlobalAudio.playMode == 1 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                                    color: GlobalAudio.playMode == 1 ? widget.accent : Colors.white54,
                                  ),
                                  onPressed: () async {
                                    GlobalAudio.playMode = GlobalAudio.playMode == 1 ? 0 : 1;
                                    await GlobalAudio.player.setLoopMode(
                                      GlobalAudio.playMode == 1 ? ja.LoopMode.one : ja.LoopMode.all,
                                    );
                                    await GlobalAudio.savePlayMode();
                                    if (mounted) setState(() {});
                                  },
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
