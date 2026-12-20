// Escuchar el PC: what the PC's speakers play (lib\mobile.ps1 /listen) played on the phone as it arrives, through
// an AudioTrack in MainActivity.kt. Not a call: the PC keeps playing it too.
import 'dart:async';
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

class PcListener {
  PcListener._();
  static final instance = PcListener._();
  static const _channel = MethodChannel('claudemaxxing/listen');

  StreamSubscription<List<int>>? _sub;
  bool get active => _sub != null;

  /// Called once when the sound stops on its own (the PC went away), with why.
  void Function(String error)? onEnd;

  Future<void> start(Api api) async {
    await stop();
    final aligner = FrameAligner(4); // 16-bit stereo
    await _channel.invokeMethod('start', {'rate': 48000});
    _sub = api.listen().listen(
      (chunk) {
        final frames = aligner.add(chunk);
        if (frames.isNotEmpty) _channel.invokeMethod('write', frames);
      },
      onError: (Object e) => _ended('$e'),
      onDone: () => _ended(''),
      cancelOnError: true,
    );
  }

  void _ended(String error) {
    unawaited(stop());
    onEnd?.call(error);
  }

  Future<void> stop() async {
    final sub = _sub;
    _sub = null;
    if (sub != null) unawaited(sub.cancel());
    await _channel.invokeMethod('stop');
  }
}
