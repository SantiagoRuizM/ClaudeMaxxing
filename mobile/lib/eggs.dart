import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'items.dart';

class EggFrames {
  EggFrames(this.still, this.thinking, this.speaking, this.interval)
      : stillImage = MemoryImage(still),
        thinkingImages = thinking.map(MemoryImage.new).toList(),
        speakingImages = speaking.map(MemoryImage.new).toList();

  factory EggFrames.fromJson(Map<String, dynamic> json) {
    List<Uint8List> decodeFrames(String key) =>
        (json[key] as List).cast<String>().map(base64Decode).toList();
    return EggFrames(
      base64Decode(json['still'] as String),
      decodeFrames('thinking'),
      decodeFrames('speaking'),
      Duration(milliseconds: json['interval'] as int),
    );
  }

  final Uint8List still;
  final List<Uint8List> thinking, speaking;
  final MemoryImage stillImage;
  final List<MemoryImage> thinkingImages, speakingImages;
  final Duration interval;

  T _frame<T>(
    String state, int tick, T idle, List<T> thinking, List<T> speaking,
  ) {
    if (state == 'thinking' && thinking.isNotEmpty) {
      return thinking[tick % thinking.length];
    }
    if (state == 'speaking' && speaking.isNotEmpty) {
      return speaking[tick % speaking.length];
    }
    return idle;
  }

  Uint8List bytesAt(String state, int tick) =>
      _frame(state, tick, still, thinking, speaking);
  MemoryImage imageAt(String state, int tick) =>
      _frame(state, tick, stillImage, thinkingImages, speakingImages);
}

class EggCache {
  static final _frames = <(String, String, String?), Future<EggFrames>>{};
  static final _symbols = <String, String>{};

  /// Bumped when a PC changes its symbol: whoever shows one drops it and asks again.
  static final changes = ValueNotifier(0);

  static String? symbolOf(String pin) => _symbols[pin];

  /// In the phone's cache folder; Widgets.kt reads it too.
  static String fileName(String symbol, String color) => 'egg-$symbol-${color.replaceAll('#', '')}.json';

  /// The symbol the PC says it has now (`/state`), changed there or from a phone.
  static void use(String pin, String symbol) {
    if (_symbols[pin] == symbol) return;
    _symbols[pin] = symbol;
    _frames.removeWhere((key, _) => key.$1 == pin && key.$3 == null);
    changes.value++;
  }

  /// [symbol]: that one, whatever the PC has on (the list of symbols).
  static Future<EggFrames> of(Api api, String color, [String? symbol]) {
    final key = (api.pc.pin, color, symbol);
    return _frames.putIfAbsent(key, () async {
      try {
        return await _load(api, color, symbol ?? _symbols[api.pc.pin]);
      } catch (_) {
        _frames.remove(key);
        rethrow;
      }
    });
  }

  /// Kept on the phone (some 200 KB each), so the app opens with them drawn; asked again after a week, in case the PC
  /// draws them another way.
  static Future<EggFrames> _load(Api api, String color, String? symbol) async {
    File? file;
    try {
      if (symbol != null) file = File('${(await getTemporaryDirectory()).path}/${fileName(symbol, color)}');
    } on Object {
      // Nowhere to keep it.
    }
    EggFrames? kept;
    if (file != null && file.existsSync()) {
      try {
        kept = EggFrames.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
        if (DateTime.now().difference(file.lastModifiedSync()) < const Duration(days: 7)) return kept;
      } on Object {
        // Cut short while it was written: asked for again.
      }
    }
    try {
      final now = await api.eggs(color, symbol);
      final frames = EggFrames.fromJson(now);
      try {
        file?.writeAsStringSync(jsonEncode(now));
      } on Object {
        // No room.
      }
      return frames;
    } on ApiError {
      if (kept != null) return kept;
      rethrow;
    }
  }
}

/// One clock for every icon moving: they all change in the same frame, and it stops when none moves.
class _Beat extends ChangeNotifier {
  static final _all = <Duration, _Beat>{};
  static _Beat every(Duration interval) => _all.putIfAbsent(interval, () => _Beat(interval));

  _Beat(this._interval);
  final Duration _interval;
  Timer? _timer;
  int tick = 0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(_interval, (_) {
      tick++;
      notifyListeners();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _timer?.cancel();
    _timer = null;
  }
}

class Egg extends StatefulWidget {
  const Egg({
    super.key,
    required this.api,
    required this.color,
    required this.state,
    this.symbol,
    this.size = 28,
  });

  final Api api;
  final String color, state;
  final String? symbol;
  final double size;

  @override
  State<Egg> createState() => _EggState();
}

class _EggState extends State<Egg> {
  EggFrames? _frames;
  _Beat? _beat;
  bool _loading = false;
  bool _onScreen = true;

  @override
  void initState() {
    super.initState();
    EggCache.changes.addListener(_symbolChanged);
    _load();
  }

  // Still in a tab or a page that is not in front.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.of(context);
    _sync();
  }

  // The one before must not stay on screen while the new one arrives.
  void _symbolChanged() {
    if (widget.symbol != null) return;
    setState(() => _frames = null);
    _sync();
    _load();
  }

  @override
  void didUpdateWidget(Egg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.color != widget.color ||
        oldWidget.symbol != widget.symbol) {
      _frames = null;
      _loading = false;
      _sync();
    } else if (oldWidget.state != widget.state) {
      _sync();
    }
    if (_frames == null && !_loading) _load();
  }

  Future<void> _load() async {
    final api = widget.api;
    final color = widget.color;
    final symbol = widget.symbol;
    final change = EggCache.changes.value;
    _loading = true;
    EggFrames? frames;
    try {
      frames = await EggCache.of(api, color, symbol);
    } catch (_) {
      // Keep the colored fallback and retry on the next state refresh.
    }
    if (!mounted || widget.api != api || widget.color != color || widget.symbol != symbol) return;
    // A named symbol is the same whichever is on.
    if (symbol == null && change != EggCache.changes.value) return;
    setState(() {
      _loading = false;
      _frames = frames;
    });
    _sync();
  }

  void _sync() {
    final frames = _frames;
    final beat = frames != null && _onScreen && widget.state != 'idle' ? _Beat.every(frames.interval) : null;
    if (beat == _beat) return;
    _beat?.removeListener(_move);
    _beat = beat;
    beat?.addListener(_move);
  }

  void _move() => setState(() {});

  @override
  void dispose() {
    EggCache.changes.removeListener(_symbolChanged);
    _beat?.removeListener(_move);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frames = _frames;
    // Its own layer: it moves without the list around it being painted again.
    return RepaintBoundary(child: SizedBox.square(
      dimension: widget.size,
      child: frames == null
          ? Center(
              child: CircleAvatar(
                radius: widget.size / 4,
                backgroundColor:
                    hexColor(widget.color) ?? Theme.of(context).colorScheme.primary,
              ),
            )
          : Image(image: frames.imageAt(widget.state, _beat?.tick ?? 0), gaplessPlayback: true),
    ));
  }
}
