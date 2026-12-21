// The headphones' press and hold (VoiceActivity.kt): the PC's music stops, you say something, and the PC sends it where
// Haiku understands it goes (lib\mobiledictate.ps1): an open session, a new one, or a WhatsApp that waits for your yes.
// CallService.kt listens and speaks, as in a call; a dictation is over once it is sent.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'call.dart';
import 'listen.dart';
import 'strings.dart';

enum DictationStep { off, starting, listening, routing, confirming, sending, closing }

class Dictation {
  Dictation._();
  static final instance = Dictation._();
  static const voice = MethodChannel('claudemaxxing/voice');
  static const _answerWithin = Duration(minutes: 1);

  @visibleForTesting
  Duration pollEvery = const Duration(seconds: 1);

  DictationStep step = DictationStep.off;
  bool get active => step != DictationStep.off;

  Api? _api;
  Future<bool>? _paused; // the PC's music was playing, and stopped for this
  Timer? _unanswered;
  int _run = 0; // answers of a dictation that ended are ignored
  String _id = '';
  bool _whatsApp = false; // the headphones' WhatsApp gesture: it goes to a chat, never to a session

  /// The headphones' volume up dictates a WhatsApp (PcSpeaker.kt): on once Android linked the app with them.
  final whatsAppGesture = ValueNotifier(false);

  Future<void> setWhatsAppGesture(bool on) async {
    try {
      whatsAppGesture.value = await voice.invokeMethod<bool>(on ? 'link' : 'unlink') ?? false;
    } on PlatformException {
      // Android has no such dialog here: it stays off.
    }
  }
  String _question = '';
  bool _questionHeard = false;

  /// From the app's start: [api] is the PC on screen when the headphone is held.
  Future<void> attach(Api Function() api) async {
    voice.setMethodCallHandler((call) async {
      if (call.method == 'hold') await hold(api(), whatsApp: call.arguments == 'whatsapp');
    });
    try {
      final pending = await voice.invokeMethod<Object>('pending');
      if (pending == true || pending == 'whatsapp') await hold(api(), whatsApp: pending == 'whatsapp');
      whatsAppGesture.value = await voice.invokeMethod<bool>('linked') ?? false;
    } on MissingPluginException {
      // Tests, and platforms without the headphones' button.
    }
  }

  void detach() => voice.setMethodCallHandler(null);

  Future<void> hold(Api api, {bool whatsApp = false}) async {
    if (Call.instance.active) return Call.instance.press('talk'); // the microphone is the call's
    if (active) return _press('talk');
    final run = ++_run;
    _api = api;
    _whatsApp = whatsApp;
    step = DictationStep.starting;
    _paused = PcListener.instance.active ? api.music(false).catchError((Object _) => false) : null;
    Call.channel.setMethodCallHandler(_event);
    var started = false;
    try {
      started = await Call.channel.invokeMethod<bool>('start', {...callExtras(api, S.dictateTitle), 'brief': 'yes'}) == true;
    } on PlatformException {
      // No microphone: said by the return below.
    }
    if (!started && run == _run) await _end();
  }

  Future<void> _end() async {
    if (!active) return;
    _run++;
    step = DictationStep.off;
    _unanswered?.cancel();
    await Call.channel.invokeMethod('stop');
    final paused = _paused;
    _paused = null;
    try {
      if (paused != null && await paused) await _api?.music(true);
    } on ApiError catch (_) {
      // The PC is gone, and its music with it.
    }
  }

  void _say(String text, DictationStep next) {
    step = next;
    _unanswered?.cancel();
    unawaited(Call.channel.invokeMethod('say', {'text': text, 'chime': false}));
  }

  void _listen() {
    step = DictationStep.listening;
    _unanswered?.cancel();
    unawaited(Call.channel.invokeMethod('listen'));
  }

  void _ask() {
    _questionHeard = false;
    _say(_question, DictationStep.confirming);
  }

  Future<void> _event(MethodCall call) async {
    if (call.method == 'trace') {
      try {
        await _api?.dictateTrace('${call.arguments}');
      } on ApiError catch (_) {
        // Only for the PC's log.
      }
      return;
    }
    if (!active) return;
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'ready':
        if (step == DictationStep.starting) _listen();
      case 'heard':
        if (step != DictationStep.listening) return;
        final text = '${args['text'] ?? ''}'.trim();
        if (args['ok'] == true && text.isNotEmpty) {
          await _route(text);
        } else if (args['ok'] != true) {
          _say(S.dictateFailed, DictationStep.closing);
        } else {
          _say(S.dictateHeardNothing, DictationStep.closing);
        }
      case 'said':
        if (step == DictationStep.closing) await _end();
        if (step == DictationStep.confirming) {
          // Only what was heard whole can be accepted.
          _questionHeard = args['ok'] == true;
          _unanswered = Timer(_answerWithin, () => _say(S.dictateNotSent, DictationStep.closing));
        }
      case 'button':
        await _press('${args['name']}');
      case 'interrupted' || 'failed': // a phone call, or a phone without a voice
        await _end();
      case 'hangup':
        // The previous service may say goodbye after this one started.
        if (step != DictationStep.starting) await _end();
    }
  }

  /// play/pause: primary; next, or another hold: talk; previous: replay.
  Future<void> _press(String button) async {
    if (step == DictationStep.listening) {
      if (button != 'replay') await Call.channel.invokeMethod('finish');
    } else if (step == DictationStep.confirming) {
      if (button == 'replay') {
        _ask();
      } else if (button == 'talk') {
        _listen();
      } else if (_questionHeard) {
        final run = _run;
        _say(S.dictateSending, DictationStep.sending);
        await _follow(run, () => _api!.confirmDictation(_id));
      }
    }
  }

  Future<void> _route(String text) async {
    final run = _run;
    step = DictationStep.routing;
    await _follow(run, () async => _id = await _api!.dictate(text, to: _whatsApp ? 'whatsapp' : null));
  }

  /// Asks the PC until the job needs the user or is over.
  Future<void> _follow(int run, Future<void> Function() start) async {
    try {
      await start();
      var lost = 0;
      while (run == _run) {
        await Future<void>.delayed(pollEvery);
        if (run != _run) return;
        final Map<String, dynamic> job;
        try {
          job = await _api!.dictation(_id);
          lost = 0;
        } on ApiError catch (e) {
          if (e.status != 0 || ++lost > 5) rethrow;
          continue;
        }
        if (run != _run) return;
        final name = '${job['name']}';
        switch (job['state']) {
          case 'confirm':
            _question = S.dictateConfirm(name, '${job['text']}');
            return _ask();
          case 'done':
            return _say(job['kind'] == 'new' ? S.dictateOpened(name) : S.dictateSent(name), DictationStep.closing);
          case 'error':
            return _say('${job['message']}', DictationStep.closing);
        }
      }
    } on ApiError catch (_) {
      if (run == _run) _say(S.dictateLost, DictationStep.closing);
    }
  }
}
