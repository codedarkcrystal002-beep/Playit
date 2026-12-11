import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GlobalAudio {
  static final ja.AndroidEqualizer equalizer = ja.AndroidEqualizer();
  static final ja.AndroidLoudnessEnhancer loudness = ja.AndroidLoudnessEnhancer();
  static final ja.AudioPlayer player = ja.AudioPlayer(
    audioPipeline: ja.AudioPipeline(androidAudioEffects: [loudness, equalizer]),
  );
  static List<AssetEntity> queue = [];
  static int index = 0;
  static final ValueNotifier<AssetEntity?> currentSong = ValueNotifier(null);
  static Timer? sleepTimer;
  static int sleepMode = 0;
  static final ValueNotifier<int> sleepRemainingSec = ValueNotifier(0);
  static int playMode = 0;
  static bool _listenerAttached = false;
  static String? wallPath;
  
  static bool eqOn = true;
  static String eqPreset = 'Normal';
  static List<double> eqBands = [0.1, 0.0, 0.0, 0.0, 0.1];
  static String eqReverb = 'None';
  static double eqBass = 0.0;
  static double eqVirt = 0.0;

    static Future<void> loadEqState() async {
    final p = await SharedPreferences.getInstance();
    eqOn = p.getBool('eq_on') ?? true;
    eqPreset = p.getString('eq_preset') ?? 'Normal';
    final savedBands = p.getStringList('eq_bands');
    if (savedBands != null && savedBands.length == 5) {
      eqBands = savedBands.map((e) => double.tryParse(e) ?? 0.0).toList();
    }
    eqReverb = p.getString('eq_reverb') ?? 'None';
    eqBass = p.getDouble('eq_bass') ?? 0.0;
    eqVirt = p.getDouble('eq_virt') ?? 0.0;
    playMode = p.getInt('play_mode') ?? 0;
    await player.setLoopMode(playMode == 1 ? ja.LoopMode.one : ja.LoopMode.off);
    await applyEqualizer();
  }

  static Future<void> savePlayMode() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('play_mode', playMode);
  }
  

  static Future<void> saveEqState() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('eq_on', eqOn);
    await p.setString('eq_preset', eqPreset);
    await p.setStringList('eq_bands', eqBands.map((e) => e.toString()).toList());
    await p.setString('eq_reverb', eqReverb);
    await p.setDouble('eq_bass', eqBass);
    await p.setDouble('eq_virt', eqVirt);
  }

  static Future<void> applyEqualizer() async {
    try {
      await equalizer.setEnabled(eqOn);
      await loudness.setEnabled(eqOn && (eqBass > 0 || eqVirt > 0));
      await player.setPitch(eqOn && eqReverb != 'None' ? 0.97 : 1.0);
      if (eqOn) {
        await loudness.setTargetGain((eqBass * 0.8) + (eqVirt * 0.4));
        final params = await equalizer.parameters;
        final bands = params.bands;
        final minDb = params.minDecibels;
        final maxDb = params.maxDecibels;
        for (int i = 0; i < bands.length && i < eqBands.length; i++) {
          final val = eqBands[i];
          final gain = val >= 0 ? val * maxDb : -val * minDb;
          await bands[i].setGain(gain.clamp(minDb, maxDb).toDouble());
        }
      }
    } catch (_) {}
  }

  static void initListener() {
    if (_listenerAttached) return;
    _listenerAttached = true;
    loadEqState();
    player.playerStateStream.listen((s) {
      if (s.processingState == ja.ProcessingState.completed) {
        if (sleepMode == -1) {
          player.pause();
          sleepMode = 0;
          sleepRemainingSec.value = 0;
          return;
        }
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
    Uri? artUri;
    if (wallPath != null && File(wallPath!).existsSync()) {
      artUri = Uri.file(wallPath!);
    }
      final sources = <ja.AudioSource>[];
      for (final s in queue) {
        final f = await s.originFile ?? await s.file;
        if (f != null) {
          
          sources.add(
            ja.AudioSource.uri(
              Uri.file(f.path),
              tag: MediaItem(
                id: s.id,
                title: s.title ?? 'Unknown Track',
                artist: 'PLAYit Pro',
                duration: s.duration > 0 ? Duration(seconds: s.duration) : null,
                artUri: wallPath != null ? Uri.file(wallPath!) : null,              
              ),
            ),
          );
        }
      }
      await player.setAudioSource(ja.ConcatenatingAudioSource(children: sources), initialIndex: idx);
      
    await player.setLoopMode(playMode == 1 ? ja.LoopMode.one : ja.LoopMode.off);
    await applyEqualizer();
    player.play();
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
          sleepRemainingSec.value -= 1;
        }
      });
    } else {
      sleepRemainingSec.value = 0;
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
  late final Player _player;
  late final VideoController _videoCtrl;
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
  String? _subFileName;
  List<Map<String, dynamic>> _subs = [];
  Timer? _hideTimer;
  Timer? _pillTimer;
  Timer? _vidSleepTimer;
  int _vidSleepMode = 0;
  int _vidSleepSec = 0;
  double _audioSyncSec = 0.0;
  Duration _pos = Duration.zero;
    bool _isSeeking = false;
  double _dragSec = 0.0;
  
  Duration _dur = const Duration(seconds: 1);
  bool _playing = false;
  bool _ready = false;
  final List<StreamSubscription> _subsList = [];

  @override
  void initState() {
    super.initState();
    GlobalAudio.player.pause();
    _playlist = List.from(widget.videos ?? []);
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
    _resetHideTimer();
    
  }
  

  void _attachPlayerStreams() {
    _subsList.add(_player.stream.position.listen((p) {
      if (!mounted) return;
      if (!_isSeeking) _pos = p;
      if (_subs.isNotEmpty) {
        final ms = p.inMilliseconds;
        String? found;
        for (final s in _subs) {
          if (ms >= s['start'] && ms <= s['end']) { found = s['text']; break; }
        }
        if (found != _subtitleText) setState(() => _subtitleText = found);
      } else {
        setState(() {});
      }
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
    _subsList.add(_player.stream.width.listen((w) {
      final h = _player.state.height ?? 0;
      if (w != null && w > 0 && h > 0) {
        final horiz = w >= h;
        if (_isLandscape != horiz) {
          _isLandscape = horiz;
          SystemChrome.setPreferredOrientations(horiz ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : [DeviceOrientation.portraitUp]);
        }
      }
    }));
    _subsList.add(_player.stream.completed.listen((done) {
      if (!done || !mounted) return;
      if (_vidSleepMode == -1) {
        _player.pause();
        setState(() { _vidSleepMode = 0; _vidSleepSec = 0; });
        return;
      }
      if (_loopMode == 1) {
        _player.seek(Duration.zero);
        _player.play();
      } else if (_playlist.isNotEmpty) {
        if (_loopMode == 0) {
          _loadVideo(Random().nextInt(_playlist.length));
        } else if (_loopMode == 2 && _idx + 1 < _playlist.length) {
          _loadVideo(_idx + 1);
        }
      }
    }));
  }

  Future<void> _initDeviceHardware() async {
    try {
      VolumeController.instance.showSystemUI = false;
      _vol = await VolumeController.instance.getVolume();
      _bright = await ScreenBrightness().application;
    } catch (_) {}
  }

  Future<void> _loadVideo(int i) async {
    setState(() { _idx = i; _subs = []; _subtitleText = null; _subFileName = null; _ready = false; _pos = Duration.zero; _audioSyncSec = 0.0; });
    File? f = widget.file;
    if (_playlist.isNotEmpty) f = await _playlist[i].originFile ?? await _playlist[i].file;   
    if (f == null) return;

    await _player.open(Media(f.path), play: true);
    await _player.setRate(_speed);
    if (mounted) {
      setState(() => _ready = true);
      _resetHideTimer();
    }
  }

  Future<void> _captureFrame() async {
    try {
      final bytes = await _player.screenshot();
      if (bytes == null) {
        _showHudMsg('Capture Failed');
        return;
      }
            final p = await SharedPreferences.getInstance();
      final customPath = p.getString('capture_dir') ?? '/storage/emulated/0/Pictures/PLAYit';
      final dir = Directory(customPath);
      if (!await dir.exists()) await dir.create(recursive: true);
      final filePath = '${dir.path}/PLAYit_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(filePath).writeAsBytes(bytes);
      _showHudMsg('Saved to ${dir.path.split('/').last}');
    } catch (_) {
      _showHudMsg('Storage Permission Needed');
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
    Future.delayed(const Duration(milliseconds: 1100), () {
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

  Future<void> _openInternalSubtitleBrowser() async {
    Directory currentDir = Directory('/storage/emulated/0');
    if (!await currentDir.exists()) currentDir = Directory('/');
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) {
          List<FileSystemEntity> items = [];
          try {
            items = currentDir.listSync().where((e) {
              final name = e.path.split('/').last;
              if (name.startsWith('.')) return false;
              if (e is Directory) return true;
              final low = name.toLowerCase();
              return low.endsWith('.srt') || low.endsWith('.vtt') || low.endsWith('.ass') || low.endsWith('.sub');
            }).toList()
              ..sort((a, b) {
                if (a is Directory && b is! Directory) return -1;
                if (a is! Directory && b is Directory) return 1;
                return a.path.toLowerCase().compareTo(b.path.toLowerCase());
              });
          } catch (_) {}

          return Dialog(
            backgroundColor: const Color(0xFF1A1A1A),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: 380, height: 360,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Select files', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                  ),
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.reply, color: widget.accent),
                    title: const Text('Folder up', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(currentDir.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                    onTap: () {
                      if (currentDir.path != '/storage/emulated/0' && currentDir.parent.path != currentDir.path) {
                        setSt(() => currentDir = currentDir.parent);
                      }
                    },
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(child: Text('No folders or .srt/.ass files here', style: TextStyle(color: Colors.white54)))
                        : ListView.builder(
                            itemCount: items.length,
                            itemBuilder: (_, i) {
                              final ent = items[i];
                              final name = ent.path.split('/').last;
                              final isDir = ent is Directory;
                              return ListTile(
                                dense: true,
                                leading: Icon(isDir ? Icons.folder : Icons.subtitles, color: isDir ? Colors.white : widget.accent),
                                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () async {
                                  if (isDir) {
                                    setSt(() => currentDir = ent);
                                  } else {
                                    Navigator.pop(ctx);
                                    await _loadSubtitleFile(File(ent.path));
                                  }
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadSubtitleFile(File file) async {
    try {
      final raw = await file.readAsString();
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
      setState(() {
        _subs = parsed;
        _subFileName = file.path.split('/').last;
      });
      _showHudMsg('Subtitles Loaded (${parsed.length})');
    } catch (_) {
      _showHudMsg('Failed to read subtitle file');
    }
  }

  int _parseSrtTime(String t) {
    final p = t.replaceAll(',', '.').split(':');
    if (p.length < 3) return 0;
    return (((int.tryParse(p[0]) ?? 0) * 3600 + (int.tryParse(p[1]) ?? 0) * 60 + (double.tryParse(p[2]) ?? 0.0)) * 1000).toInt();
  }

  Future<void> _setAudioSync(double sec) async {
    _audioSyncSec = double.parse(sec.toStringAsFixed(1));
    try {
      await (_player.platform as dynamic).setProperty('audio-delay', _audioSyncSec.toString());
    } catch (_) {}
    setState(() {});
  }

  void _openSpeedSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Playback Speed', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [0.5, 1.0, 2.0, 3.0, 4.0].map((sp) {
                final sel = _speed == sp;
                return ChoiceChip(
                  selected: sel,
                  selectedColor: widget.accent,
                  label: Text('${sp == sp.toInt() ? sp.toInt() : sp}x', style: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
                  onSelected: (_) {
                    setState(() => _speed = sp);
                    _player.setRate(sp);
                    Navigator.pop(ctx);
                    _showHudMsg('Speed: ${sp == sp.toInt() ? sp.toInt() : sp}x');
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleOrientation() {
    setState(() => _isLandscape = !_isLandscape);
    SystemChrome.setPreferredOrientations(_isLandscape ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : [DeviceOrientation.portraitUp]);
  }

  void _openVideoTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Sleep Timer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
            const SizedBox(height: 10),
            ...[0, 15, 30, 45, 60, -1, -2].map((m) {
              String label = '$m Minutes';
              if (m == 0) label = 'Off';
              if (m == -1) label = 'Stop after this video';
              if (m == -2) label = 'Custom';
              return ListTile(
                leading: Icon(Icons.timer_outlined, color: widget.accent),
                title: Text(label),
                trailing: _vidSleepMode == m ? Icon(Icons.check, color: widget.accent) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  if (m == -2) {
                    _showCustomTimerDialog();
                  } else {
                    _startVideoCountdown(m);
                                      }
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _startVideoCountdown(int mins) {
    _vidSleepTimer?.cancel();
    setState(() {
      _vidSleepMode = mins;
      _vidSleepSec = mins > 0 ? mins * 60 : 0;
    });
    if (mins > 0) {
      _vidSleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) { t.cancel(); return; }
        if (_vidSleepSec <= 1) {
          t.cancel();
          _player.pause();
          setState(() { _vidSleepMode = 0; _vidSleepSec = 0; });
        } else {
          setState(() => _vidSleepSec -= 1);
        }
      });
      _showHudMsg('Timer set: $mins min');
    } else if (mins == -1) {
      _showHudMsg('Stop after this video');
    } else {
      _showHudMsg('Timer Off');
    }
  }

  void _showCustomTimerDialog() {
    final tc = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('Custom Timer (Minutes)'),
        content: TextField(controller: tc, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Enter minutes (e.g. 25)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final mins = int.tryParse(tc.text.trim()) ?? 0;
              Navigator.pop(ctx);
              if (mins > 0) _startVideoCountdown(mins);
            },
            child: Text('OK', style: TextStyle(color: widget.accent)),
          ),
        ],
      ),
    );
  }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    for (final s in _subsList) { s.cancel(); }
    _hideTimer?.cancel();
    _pillTimer?.cancel();
    _vidSleepTimer?.cancel();
    _player.dispose();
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
    final audioTracks = _player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final activeAudioId = _player.state.track.audio.id;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.black,
      endDrawer: Drawer(
        width: 320,
        backgroundColor: Colors.black.withValues(alpha: 0.95),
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
               : _drawerMode == 2
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconButton(icon: const Icon(Icons.arrow_back_ios, size: 18), onPressed: () => Navigator.pop(context)),
                              const Text('Subtitle', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                              const Spacer(),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: widget.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Back to video', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12)),
                              ),
                            ],
                          ),
                          const Divider(height: 20, color: Colors.white24),
                          Expanded(
                            child: ListView(
                              children: [
                                ListTile(
                                  leading: Icon(
                                    (_player.state.track.subtitle.id == 'no' && _subFileName == null)
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    color: (_player.state.track.subtitle.id == 'no' && _subFileName == null)
                                        ? widget.accent
                                        : Colors.white54,
                                  ),
                                  title: const Text('None'),
                                  onTap: () async {
                                    await _player.setSubtitleTrack(SubtitleTrack.no());
                                    setState(() {
                                      _subs = [];
                                      _subtitleText = null;
                                      _subFileName = null;
                                    });
                                  },
                                ),
                                ..._player.state.tracks.subtitle
                                    .where((t) => t.id != 'auto' && t.id != 'no')
                                    .toList()
                                    .asMap()
                                    .entries
                                    .map((e) {
                                  final st = e.value;
                                  final sel = _subFileName == null && _player.state.track.subtitle.id == st.id;
                                  final label = (st.title != null && st.title!.isNotEmpty)
                                      ? '${st.title}${st.language != null ? ' - ${st.language}' : ''}'
                                      : 'Subtitle ${e.key + 1}${st.language != null ? ' (${st.language})' : ''}';
                                  return ListTile(
                                    leading: Icon(sel ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: sel ? widget.accent : Colors.white54),
                                    title: Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white)),
                                    onTap: () async {
                                      setState(() {
                                        _subs = [];
                                        _subtitleText = null;
                                        _subFileName = null;
                                      });
                                      await _player.setSubtitleTrack(st);
                                      setState(() {});
                                    },
                                  );
                                }),
                                if (_subFileName != null)
                                  ListTile(
                                    leading: Icon(Icons.radio_button_checked, color: widget.accent),
                                    title: Text(_subFileName!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.accent)),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () => setState(() {
                                        _subs = [];
                                        _subtitleText = null;
                                        _subFileName = null;
                                      }),
                                    ),
                                  ),
                                const Divider(height: 20, color: Colors.white24),
                                ListTile(
                                  leading: Icon(Icons.folder_open, color: widget.accent),
                                  title: const Text('Select files', style: TextStyle(fontSize: 16)),
                                  onTap: _openInternalSubtitleBrowser,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
          
          : _drawerMode == 3
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  IconButton(icon: const Icon(Icons.arrow_back_ios, size: 18), onPressed: () => setState(() => _drawerMode = 1)),
                                  const Text('Audio track', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const Divider(height: 20, color: Colors.white24),
                              Expanded(
                                child: ListView(
                                                                   children: [
                                    ListTile(
                                      leading: Icon(activeAudioId == 'no' ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: activeAudioId == 'no' ? widget.accent : Colors.white54),
                                      title: const Text('None'),
                                      onTap: () async { await _player.setAudioTrack(AudioTrack.no()); setState(() {}); },
                                    ),
                                    ...audioTracks.asMap().entries.map((e) {
                                      final tr = e.value;
                                      final sel = activeAudioId == tr.id;
                                      final label = (tr.title != null && tr.title!.isNotEmpty)
                                          ? '${tr.title}${tr.language != null ? ' - ${tr.language}' : ''}'
                                          : 'Track ${e.key + 1}${tr.language != null ? ' (${tr.language})' : ''}';
                                      return ListTile(
                                        leading: Icon(sel ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: sel ? widget.accent : Colors.white54),
                                        title: Text(label, style: TextStyle(color: sel ? widget.accent : Colors.white)),
                                        onTap: () async { await _player.setAudioTrack(tr); setState(() {}); },
                                      );
                                    }),
                                    const Divider(height: 28, color: Colors.white24),
                                    Row(
                                      children: [
                                        const Text('Sync adjust', style: TextStyle(fontSize: 15)),
                                        const Spacer(),
                                        IconButton(
                                          icon: const Icon(Icons.remove_circle_outline),
                                          onPressed: () => _setAudioSync(_audioSyncSec - 0.1),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                          decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(6)),
                                          child: Text('${_audioSyncSec.toStringAsFixed(1)}s', style: const TextStyle(fontWeight: FontWeight.bold)),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.add_circle_outline),
                                          onPressed: () => _setAudioSync(_audioSyncSec + 0.1),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _drawerAction(Icons.audiotrack, 'Audio track', () => setState(() => _drawerMode = 3)),
                                _drawerAction(Icons.speed, 'Speed', () { Navigator.pop(context); _openSpeedSheet(); }),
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
                                _drawerAction(Icons.timer_outlined, 'Timer', () { Navigator.pop(context); _openVideoTimer(); }, active: _vidSleepMode != 0),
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
                final x = d.localPosition.dx;
                if (x < w * 0.33) {
                  final target = _pos - const Duration(seconds: 10);
                  _player.seek(target < Duration.zero ? Duration.zero : target);
                  _showHudMsg('-10s');
                } else if (x > w * 0.67) {
                  final target = _pos + const Duration(seconds: 10);
                  _player.seek(target > _dur ? _dur : target);
                  _showHudMsg('+10s');
                } else {
                  _player.playOrPause();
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
            if (_ready)
              SizedBox.expand(
                child: Video(
                  controller: _videoCtrl,
                  controls: NoVideoControls,
                  fit: _fitMode == 0 ? BoxFit.contain : (_fitMode == 1 ? BoxFit.cover : BoxFit.fill),
                ),
              )
            else
              CircularProgressIndicator(color: widget.accent),

            if (_nightMode) IgnorePointer(child: Container(color: Colors.black.withValues(alpha: 0.45))),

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

            if (_vidSleepSec > 0)
              Positioned(
                bottom: _showControls ? 88 : 14,
                                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                  child: Text(_fmt(Duration(seconds: _vidSleepSec)), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
                ),
              ),

            if (_pillType != 0)
              Container(
                width: 44, height: 175,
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
                        IconButton(
                          icon: Icon(Icons.closed_caption_outlined, color: _subs.isNotEmpty ? widget.accent : Colors.white),
                          tooltip: 'Subtitle',
                          onPressed: () { setState(() => _drawerMode = 2); _scaffoldKey.currentState?.openEndDrawer(); },
                        ),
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
                      child: IconButton(icon: const Icon(Icons.content_cut, color: Colors.white, size: 20), tooltip: 'Frame Capture', onPressed: _captureFrame),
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
                          Text(_fmt(_isSeeking ? Duration(seconds: _dragSec.toInt()) : _pos), style: const TextStyle(fontSize: 12)),
                          Expanded(
                            child: Slider(
                              activeColor: widget.accent,
                              inactiveColor: Colors.white30,
                              value: (_isSeeking ? _dragSec : _pos.inSeconds.toDouble()).clamp(0, _dur.inSeconds.toDouble() > 0 ? _dur.inSeconds.toDouble() : 1),
                              max: _dur.inSeconds.toDouble() > 0 ? _dur.inSeconds.toDouble() : 1,
                              onChangeStart: (v) {
                                _hideTimer?.cancel();
                                setState(() { _isSeeking = true; _dragSec = v; });
                              },
                              onChanged: (v) {
                                setState(() => _dragSec = v);
                              },
                              onChangeEnd: (v) {
                                _player.seek(Duration(seconds: v.toInt()));
                                setState(() { _pos = Duration(seconds: v.toInt()); _isSeeking = false; });
                                _resetHideTimer();
                              },
                            ),
                          ),
                          Text(_fmt(_dur), style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                      
                      Row(
                        children: [
                          IconButton(icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_filled, size: 36, color: Colors.white), onPressed: () { _player.playOrPause(); _resetHideTimer(); }),
                          if (_playlist.isNotEmpty) ...[
                            IconButton(icon: const Icon(Icons.skip_previous, size: 28), onPressed: () => _loadVideo((_idx - 1 + _playlist.length) % _playlist.length)),
                            IconButton(icon: const Icon(Icons.skip_next, size: 28), onPressed: () => _loadVideo((_idx + 1) % _playlist.length)),
                          ],
                          const Spacer(),
                          TextButton(
                            onPressed: _openSpeedSheet,
                            child: Text(_speed == 1.0 ? 'Speed' : '${_speed == _speed.toInt() ? _speed.toInt() : _speed}x', style: TextStyle(color: _speed == 1.0 ? Colors.white : widget.accent, fontWeight: FontWeight.bold)),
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
      onTap: () => setState(() => _loopMode = mode),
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
  late AnimationController _vizCtrl;
  String? _toastMsg;

  static const Map<String, List<double>> presets = {
    'Custom': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Normal': [0.1, 0.0, 0.0, 0.0, 0.1],
    'Classical': [0.6, 0.4, -0.2, 0.4, 0.6],
    'Dance': [0.8, 0.3, 0.0, 0.4, 0.5],
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Folk': [0.4, 0.2, 0.0, 0.3, -0.1],
    'Heavy Metal': [0.5, 0.2, 0.7, 0.3, 0.5],
    'Hip Hop': [0.8, 0.5, 0.0, 0.2, 0.4],
    'Jazz': [0.5, 0.3, -0.3, 0.3, 0.6],
    'Pop': [-0.2, 0.3, 0.6, 0.3, -0.2],
    'Rock': [0.7, 0.3, -0.2, 0.4, 0.7],
  };

  @override
  void initState() {
    super.initState();
    GlobalAudio.initListener();
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 12));
    _vizCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 60));
    if (GlobalAudio.player.playing) {
      _spin.repeat();
      _vizCtrl.repeat();
    }
    GlobalAudio.player.playerStateStream.listen((s) {
      if (mounted) {
        if (s.playing) {
          if (!_spin.isAnimating) _spin.repeat();
          if (!_vizCtrl.isAnimating) _vizCtrl.repeat();
        } else {
          _spin.stop();
          _vizCtrl.stop();
        }
      }
    });
  }

  void _showPlayitToast(String msg) {
    setState(() => _toastMsg = msg);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _toastMsg == msg) setState(() => _toastMsg = null);
    });
  }

  String _fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  void _openEqualizer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(icon: const Icon(Icons.arrow_back_ios, size: 18), onPressed: () => Navigator.pop(ctx)),
                  const Text('Equalizer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text(GlobalAudio.eqOn ? 'ON' : 'OFF', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(width: 6),
                  Switch(
                    activeColor: widget.accent,
                    value: GlobalAudio.eqOn,
                    onChanged: (v) async {
                      setSt(() => GlobalAudio.eqOn = v);
                      await GlobalAudio.applyEqualizer();
                      await GlobalAudio.saveEqState();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: presets.keys.map((name) {
                    final sel = GlobalAudio.eqPreset == name;
                    return GestureDetector(
                      onTap: () async {
                        setSt(() {
                          GlobalAudio.eqPreset = name;
                          if (name != 'Custom') GlobalAudio.eqBands = List.from(presets[name]!);
                        });
                        await GlobalAudio.applyEqualizer();
                        await GlobalAudio.saveEqState();
                      },
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? widget.accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: sel ? widget.accent : Colors.white38),
                        ),
                        child: Text(name, style: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: ['60Hz', '230Hz', '910Hz', '3600Hz', '14000Hz'].asMap().entries.map((e) {
                  return Column(
                    children: [
                      SizedBox(
                        height: 130,
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            activeColor: GlobalAudio.eqOn ? widget.accent : Colors.white24,
                            inactiveColor: Colors.white24,
                            min: -1.0, max: 1.0,
                            value: GlobalAudio.eqBands[e.key],
                            onChanged: !GlobalAudio.eqOn
                                ? null
                                : (v) async {
                                    setSt(() { GlobalAudio.eqPreset = 'Custom'; GlobalAudio.eqBands[e.key] = v; });
                                    await GlobalAudio.applyEqualizer();
                                    await GlobalAudio.saveEqState();
                                  },
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(e.value, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    ],
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Text('Reverb', style: TextStyle(color: Colors.white70, fontSize: 15)),
                  const SizedBox(width: 18),
                  DropdownButton<String>(
                    value: GlobalAudio.eqReverb,
                    dropdownColor: Colors.black,
                    underline: const SizedBox.shrink(),
                    iconEnabledColor: widget.accent,
                    style: TextStyle(color: widget.accent, fontSize: 15, fontWeight: FontWeight.bold),
                    items: ['None', 'Small Room', 'Medium Room', 'Large Room', 'Medium Hall', 'Large Hall', 'Plate']
                        .map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                    onChanged: !GlobalAudio.eqOn
                        ? null
                        : (v) async {
                            setSt(() => GlobalAudio.eqReverb = v ?? 'None');
                            await GlobalAudio.applyEqualizer();
                            await GlobalAudio.saveEqState();
                          },
                  ),
                ],
              ),
              const Divider(height: 24, color: Colors.white24),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('BassBooster', style: TextStyle(color: Colors.white70)),
                        Slider(activeColor: widget.accent, min: 0.0, max: 1.0, value: GlobalAudio.eqBass, onChanged: !GlobalAudio.eqOn ? null : (v) async { setSt(() => GlobalAudio.eqBass = v); await GlobalAudio.applyEqualizer(); await GlobalAudio.saveEqState(); }),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Virtualizer', style: TextStyle(color: Colors.white70)),
                        Slider(activeColor: widget.accent, min: 0.0, max: 1.0, value: GlobalAudio.eqVirt, onChanged: !GlobalAudio.eqOn ? null : (v) async { setSt(() => GlobalAudio.eqVirt = v); await GlobalAudio.applyEqualizer(); await GlobalAudio.saveEqState(); }),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sleep Timer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
              const SizedBox(height: 10),
              ...[0, 15, 30, 45, 60, -1, -2].map((m) {
                String label = '$m Minutes';
                if (m == 0) label = 'Off';
                if (m == -1) label = 'Stop after this track';
                if (m == -2) label = 'Custom';
                return ListTile(
                  leading: Icon(Icons.timer_outlined, color: widget.accent),
                  title: Text(label),
                  trailing: GlobalAudio.sleepMode == m ? Icon(Icons.check, color: widget.accent) : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    if (m == -2) {
                      final tc = TextEditingController();
                      showDialog(
                        context: context,
                        builder: (dCtx) => AlertDialog(
                          backgroundColor: Colors.black,
                          title: const Text('Custom Timer (Minutes)'),
                          content: TextField(controller: tc, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Enter minutes')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                            TextButton(
                              onPressed: () {
                                final mins = int.tryParse(tc.text.trim()) ?? 0;
                                Navigator.pop(dCtx);
                                if (mins > 0) {
                                  GlobalAudio.setSleepTimer(mins);
                                  setState(() {});
                                  _showPlayitToast('OK, your sleep timer is set');
                                }
                              },
                              child: Text('OK', style: TextStyle(color: widget.accent)),
                            ),
                          ],
                        ),
                      );
                    } else {
                      GlobalAudio.setSleepTimer(m);
                      setState(() {});
                      _showPlayitToast(m == 0 ? 'Sleep timer turned off' : (m == -1 ? 'Will stop after this track' : 'OK, your sleep timer is set'));
                    }
                  },
                );
              }),
            ],
          ),
        ),
      );
  }

  void _openQueue() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.black,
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
  void dispose() { _spin.dispose(); _vizCtrl.dispose(); super.dispose(); }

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
              body: Stack(
                alignment: Alignment.center,
                children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Spacer(),
                          SizedBox(
                            width: 290,
                            height: 290,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                RepaintBoundary(
                                  child: AnimatedBuilder(
                                    animation: _vizCtrl,
                                    builder: (_, __) => CustomPaint(
                                      size: const Size(290, 290),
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
                                    width: 210,
                                    height: 210,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black,
                                      border: Border.all(color: Colors.white24, width: 4),
                                      boxShadow: [BoxShadow(color: widget.accent.withValues(alpha: 0.35), blurRadius: 24)],
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 88,
                                        height: 88,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          image: artPath != null && File(artPath).existsSync()
                                              ? DecorationImage(image: FileImage(File(artPath)), fit: BoxFit.cover)
                                              : null,
                                          gradient: artPath == null
                                              ? LinearGradient(colors: [widget.accent, widget.accent.withValues(alpha: 0.4)])
                                              : null,
                                        ),
                                        child: artPath == null ? const Icon(Icons.music_note, size: 36, color: Colors.black) : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          
                  
                      
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconButton(icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? widget.accent : Colors.white70, size: 28), onPressed: () { widget.onToggleFav(song.id); setState(() {}); }),
                          IconButton(icon: const Icon(Icons.tune, color: Colors.white70, size: 26), onPressed: _openEqualizer),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(icon: Icon(Icons.timer_outlined, color: GlobalAudio.sleepMode != 0 ? widget.accent : Colors.white70, size: 26), onPressed: _openTimer),
                              ValueListenableBuilder<int>(
                                valueListenable: GlobalAudio.sleepRemainingSec,
                                builder: (_, sec, __) {
                                  if (sec <= 0) return const SizedBox.shrink();
                                  return Text(_fmt(Duration(seconds: sec)), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500));
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                      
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
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: GlobalAudio.playMode == 2 ? widget.accent : Colors.white54,
                            ),
                            onPressed: () async {
                              GlobalAudio.playMode = GlobalAudio.playMode == 2 ? 0 : 2;
                              await GlobalAudio.player.setLoopMode(ja.LoopMode.all);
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
                    ],
                  ),
                  
                  
                  if (_toastMsg != null)
                    Positioned(
                      bottom: 24,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 8)]),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_circle_fill, color: widget.accent, size: 20),
                            const SizedBox(width: 8),
                            Text(_toastMsg!, style: const TextStyle(color: Colors.black, fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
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
    const radius = 110.0;
    const bars = 68;
    final paint = Paint()..color = color.withValues(alpha: 0.88)..strokeWidth = 2.6..strokeCap = StrokeCap.round;
    final bassPulse = pow((sin(phase * 2 * pi * 1.8) + 1) / 2, 2.2).toDouble();
    for (int i = 0; i < bars; i++) {
      final angle = (i * 2 * pi) / bars;
      final w1 = sin(i * 0.35 + phase * 6.5);
      final w2 = cos(i * 0.65 - phase * 4.2);
      final w3 = sin(i * 0.18 + phase * 9.0);
      final wave = ((w1 * 0.45 + w2 * 0.35 + w3 * 0.20) + 1) / 2;
      final energy = isPlaying ? (bassPulse * 0.45 + wave * 0.55).clamp(0.08, 1.0) : 0.0;
      final barLen = 4.0 + energy * 24.0;
      final p1 = Offset(center.dx + cos(angle) * radius, center.dy + sin(angle) * radius);
      final p2 = Offset(center.dx + cos(angle) * (radius + barLen), center.dy + sin(angle) * (radius + barLen));
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CircleVisualizerPainter old) => old.phase != phase || old.isPlaying != isPlaying;
}
