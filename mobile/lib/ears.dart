// What is dictated to the phone (a message, a call, the headphones), written by the PC: the microphone goes there in
// pieces (Kotlin's PcMic) and TinyASR's text comes back as it is said (GET and POST /hear, lib\mobiledictate.ps1).
// Android's recognizer does it when the PC can't.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'api.dart';
import 'logic.dart';

typedef Heard = ({bool ok, String text});

class Ears {
  /// Listens to what [add] brings, in [language], until a pause ends it or [finish]; [onText] gets the text so far.
  Ears(this._api, this._language, {this.onText}) {
    unawaited(_run());
  }

  final Api _api;
  final String _language;
  final void Function(String text)? onText;

  @visibleForTesting
  static Duration every = const Duration(milliseconds: 250);
  static const _giveUp = Duration(seconds: 10);

  final String _id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
  final _waiting = BytesBuilder(copy: false);
  final _heard = Completer<Heard>();
  final _sinceAudio = Stopwatch()..start();
  bool _ending = false;
  int _bytes = 0;
  String _text = '';

  /// The phone's language when [api]'s PC hears in it; null leaves it to Android's recognizer.
  static Future<String?> language(Api api) async {
    final mine = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    try {
      return (await api.hearing().timeout(const Duration(seconds: 3))).contains(mine) ? mine : null;
    } on Exception catch (_) {
      return null; // an older PC, or one that doesn't answer
    }
  }

  /// All that was said. Not ok when the PC was lost halfway: the text is then what it had written.
  Future<Heard> get result => _heard.future;

  void add(Uint8List pcm) {
    if (_ending) return;
    _sinceAudio.reset();
    _bytes += pcm.length;
    _waiting.add(pcm);
  }

  void finish() => _ending = true;

  void cancel() => _end(false);

  void _end(bool ok) {
    _ending = true;
    if (!_heard.isCompleted) _heard.complete((ok: ok, text: _text));
  }

  Future<void> _run() async {
    final sinceEnd = Stopwatch();
    for (var number = 0; !_heard.isCompleted;) {
      await Future<void>.delayed(every);
      final last = _ending;
      if (last) sinceEnd.start();
      if (sinceEnd.elapsed > _giveUp || (!last && _sinceAudio.elapsed > _giveUp)) return _end(false);
      if (_waiting.isEmpty && !last) continue;
      final Map<String, dynamic>? answer = await _send(number++, _waiting.takeBytes(), last);
      if (_heard.isCompleted) return;
      if (answer == null || '${answer['error'] ?? ''}'.isNotEmpty) return _end(false);
      final said = '${answer['said']}';
      final text = '$said ${answer['open']}'.trim();
      if (text != _text) {
        _text = text;
        onText?.call(text);
      }
      if (answer['done'] == true) return _end(true);
      if (doneTalking(words: text.isNotEmpty, quietMs: (answer['quiet'] as num).toInt(), heardMs: _bytes ~/ 32)) finish();
    }
  }

  // The same piece again when its answer was lost: the PC takes it once.
  Future<Map<String, dynamic>?> _send(int number, Uint8List pcm, bool last) async {
    for (var tries = 0; tries < 4 && !_heard.isCompleted; tries++) {
      try {
        return await _api.hear(_id, number, _language, pcm, last: last);
      } on ApiError catch (e) {
        if (e.status != 0) return null;
        await Future<void>.delayed(every);
      }
    }
    return null;
  }
}
