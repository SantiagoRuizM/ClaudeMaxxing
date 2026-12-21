// Escuchar el PC: what the PC's speakers play (lib\mobile.ps1 /listen) played on the phone as it arrives, through
// PcSpeaker.kt. Not a call: the PC keeps playing it too. On a metered network (mobile data) it asks for AAC, about
// 58 MB an hour instead of 690; decided again at each connection, so Wi-Fi gets the full sound back.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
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

/// Its listeners hear when [active], [reconnecting] or [compressed] change.
class PcListener extends ChangeNotifier {
  PcListener._();
  static final instance = PcListener._();
  static const _channel = MethodChannel('claudemaxxing/listen');
  // With nothing from the PC this long (not even its keep-alive frame), it is given up: the PC is off or the phone has no network.
  static const giveUpAfter = Duration(minutes: 2);

  Api? _api;
  StreamSubscription<List<int>>? _sub;
  Timer? _retry;
  int _attempt = 0;
  int _run = 0; // bumped by stop: a connection started before belongs to an old run
  DateTime _lastData = DateTime.now();

  /// On, from start until stop or giving up; reconnecting while on but the connection dropped.
  bool get active => _api != null;
  bool reconnecting = false;

  /// The connection in use asks for AAC (a metered network).
  bool compressed = false;

  /// Called once when it gives up on its own, with why.
  void Function(String error)? onEnd;

  Future<void> start(Api api) async {
    await stop();
    _channel.setMethodCallHandler(_onNative);
    await _channel.invokeMethod('start', {'rate': 48000});
    _api = api;
    _attempt = 0;
    _lastData = DateTime.now();
    notifyListeners();
    unawaited(_connect());
  }

  /// The headphones' buttons, as the media actions of the PC's Sonido section (lib\mobile.ps1).
  Future<void> _onNative(MethodCall call) async {
    if (call.method != 'button') return;
    try {
      await _api?.action('sound', call.arguments as String, null);
    } on ApiError catch (_) {
      // The PC didn't answer: with the phone in a pocket there is nobody to tell, and they can press again.
    }
  }

  Future<void> _connect() async {
    final api = _api;
    final run = _run;
    if (api == null) return;
    final aac = await _channel.invokeMethod<bool>('metered') ?? false;
    await _channel.invokeMethod('reset');
    if (run != _run) return; // stopped meanwhile
    if (aac != compressed) {
      compressed = aac;
      notifyListeners();
    }
    final aligner = FrameAligner(4); // 16-bit stereo
    var got = false;
    _sub = api.listen(aac: aac).listen(
      (chunk) {
        final data = aac ? Uint8List.fromList(chunk) : aligner.add(chunk);
        if (data.isEmpty) return;
        got = true;
        _attempt = 0;
        _lastData = DateTime.now();
        if (reconnecting) {
          reconnecting = false;
          notifyListeners();
        }
        _channel.invokeMethod(aac ? 'aac' : 'write', data);
      },
      onError: (Object e) => _dropped(e, got),
      onDone: () => _dropped(null, got),
      cancelOnError: true,
    );
  }

  // The connection dropped (a network blip, the phone changing networks): what the track holds plays out, and it
  // tries again; the sound resumes where the PC is (LiveEdge.kt).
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
      notifyListeners();
    }
    _retry = Timer(Duration(seconds: retryDelay(++_attempt)), () => unawaited(_connect()));
  }

  Future<void> stop() async {
    final sub = _sub;
    _run++;
    _api = null;
    _sub = null;
    _retry?.cancel();
    _retry = null;
    reconnecting = false;
    if (sub != null) unawaited(sub.cancel());
    await _channel.invokeMethod('stop');
    notifyListeners();
  }
}
