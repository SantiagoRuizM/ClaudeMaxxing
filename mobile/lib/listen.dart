// Escuchar el PC: what the PC's speakers play (lib\mobile.ps1 /listen) played on the phone as it arrives, through
// an AudioTrack in MainActivity.kt. Not a call: the PC keeps playing it too.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'api.dart';

/// Cuts a byte stream into whole frames of [frame] bytes: what [add] returns, the rest kept for the next chunk.
class FrameAligner {
  FrameAligner(this.frame);
  final int frame;
  final _rest = BytesBuilder();

  Uint8List add(List<int> chunk) {
    _rest.add(chunk);
    final all = _rest.takeBytes();
    final whole = all.length - all.length % frame;
    _rest.add(Uint8List.sublistView(all, whole));
    return Uint8List.sublistView(all, 0, whole);
  }
}

/// Seconds to wait before the [attempt]th reconnection (from 1): 1, 2, 3... up to 5.
int retryDelay(int attempt) => min(5, max(1, attempt));

class PcListener {
  PcListener._();
  static final instance = PcListener._();
  static const _channel = MethodChannel('claudemaxxing/listen');
  // With nothing from the PC this long (not even its keep-alive frame), it is given up: the PC is off or the phone has no network.
  static const giveUpAfter = Duration(minutes: 2);

  Api? _api;
  StreamSubscription<List<int>>? _sub;
  Timer? _retry;
  int _attempt = 0;
  DateTime _lastData = DateTime.now();

  /// On, from start until stop or giving up; reconnecting while on but the connection dropped.
  bool get active => _api != null;
  bool reconnecting = false;

  /// Called when [active] or [reconnecting] change.
  void Function()? onChange;

  /// Called once when it gives up on its own, with why.
  void Function(String error)? onEnd;

  Future<void> start(Api api) async {
    await stop();
    await _channel.invokeMethod('start', {'rate': 48000});
    _api = api;
    _attempt = 0;
    _lastData = DateTime.now();
    _connect();
  }

  void _connect() {
    final api = _api;
    if (api == null) return;
    final aligner = FrameAligner(4); // 16-bit stereo
    var got = false;
    _sub = api.listen().listen(
      (chunk) {
        final frames = aligner.add(chunk);
        if (frames.isEmpty) return;
        got = true;
        _attempt = 0;
        _lastData = DateTime.now();
        if (reconnecting) {
          reconnecting = false;
          onChange?.call();
        }
        _channel.invokeMethod('write', frames);
      },
      onError: (Object e) => _dropped(e, got),
      onDone: () => _dropped(null, got),
      cancelOnError: true,
    );
  }

  // The connection dropped (a network blip, the phone changing networks): what the track holds plays out, and it
  // tries again; the sound resumes where the PC is.
  void _dropped(Object? error, bool got) {
    _sub = null;
    final api = _api;
    if (api == null) return;
    if ((error is ApiError && error.status == 401) || DateTime.now().difference(_lastData) > giveUpAfter) {
      unawaited(stop());
      onEnd?.call(error == null ? '' : '$error');
      return;
    }
    // Nothing came through this address: ask all of the PC's addresses next time (Wi-Fi to mobile data).
    if (!got) api.pc.lastHost = null;
    if (!reconnecting) {
      reconnecting = true;
      onChange?.call();
    }
    _retry = Timer(Duration(seconds: retryDelay(++_attempt)), _connect);
  }

  Future<void> stop() async {
    final sub = _sub;
    _api = null;
    _sub = null;
    _retry?.cancel();
    _retry = null;
    reconnecting = false;
    if (sub != null) unawaited(sub.cancel());
    await _channel.invokeMethod('stop');
    onChange?.call();
  }
}
