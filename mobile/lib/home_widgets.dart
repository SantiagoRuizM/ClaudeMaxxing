// The home screen widgets (Widgets.kt draws them): what they show, and what their buttons ask the PC for. The app
// feeds them while it runs; with it closed, Android runs widgetMain (main.dart) every half hour and on each tap.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat.dart';
import 'notify.dart';
import 'store.dart';
import 'strings.dart';

/// What the widgets show of the PC's /state.
String widgetState(String pc, Map<String, dynamic> state) {
  final plan = state['plan'] as Map? ?? {};
  Map<String, Object> window(Object? w) =>
      {'percent': (w is Map ? w['percent'] as num? : null)?.toInt() ?? -1, 'reset': w is Map ? '${w['reset'] ?? ''}' : ''};
  return jsonEncode({
    'pc': pc,
    'session': window(plan['session']),
    'week': window(plan['weekly']),
    'icon': statusIcon('${state['symbol'] ?? 'egg'}'),
    'sessions': [
      for (final s in (state['sessions'] as List? ?? []).cast<Map>())
        {
          'id': '${s['id']}',
          'name': '${s['name']}',
          'folder': '${s['folder']}',
          'state': '${s['state']}',
          'label': S.notificationState('${s['state']}'),
        }
    ],
  });
}

List<Map<String, dynamic>> _items(Map<String, dynamic> section) => (section['items'] as List? ?? []).cast<Map<String, dynamic>>();

/// The song in the PC's Sonido section: its only row (Get-MobileSoundItems, lib\mobile.ps1).
String widgetSong(Map<String, dynamic> section) {
  final items = _items(section);
  final song = items.where((i) => i['t'] == 'row').firstOrNull;
  return jsonEncode({
    'title': '${song?['label'] ?? ''}',
    'by': '${song?['sub'] ?? ''}',
    'playing': song?['tone'] == 'ok',
    'muted': items.any((i) => i['id'] == 'pc-mute' && i['on'] == true),
  });
}

/// The last thing a session's voice said ([note] as the PC's /voices lists it), or nothing yet.
String widgetSaid(Map<String, dynamic>? note, DateTime now) {
  if (note == null) return '';
  final at = DateTime.tryParse('${note['at']}')?.toLocal();
  final day = at == null ? '' : dayLabel(DateTime(at.year, at.month, at.day), now);
  final time = timeLabel(note['at']);
  return jsonEncode({
    'session': '${note['session']}',
    'name': '${note['name']}',
    'text': '${note['text']}',
    'time': day == S.today ? time : '$day $time'.trim(),
  });
}

class HomeWidgets {
  HomeWidgets._();
  static final instance = HomeWidgets._();
  static const channel = MethodChannel('claudemaxxing/widgets');
  static const _pcKey = 'widgetPc';

  /// Windows takes a moment to say what plays after a media key.
  @visibleForTesting
  Duration songSettles = const Duration(seconds: 1);

  String _pin = '';
  int _polls = 0;

  /// From the app's start: [api] is the PC on screen, and [open] goes where a widget was tapped.
  Future<void> attach(Api Function() api, Future<void> Function(String what) open) async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'act') return act(api(), '${call.arguments}');
      if (call.method == 'open') await open('${call.arguments}');
      return null;
    });
    try {
      final what = await channel.invokeMethod<String>('pending');
      if (what != null) await open(what);
    } on MissingPluginException {
      // Tests, and platforms without these widgets.
    }
  }

  void detach() => channel.setMethodCallHandler(null);

  /// True when the music widget is on the home screen: only then is the song worth asking for.
  Future<bool> _save(Map<String, Object> parts) async {
    try {
      return await channel.invokeMethod<bool>('save', parts) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> _song(Api api) async => _save({'online': true, 'song': widgetSong(await api.section('sound'))});

  /// The app's poll, every 3 seconds: Widgets.kt redraws only what changed. The song goes every 30 seconds.
  Future<void> feed(Api api, Map<String, dynamic> state, Map<String, dynamic>? said) async {
    if (_pin != api.pc.pin) {
      _pin = api.pc.pin;
      _polls = 0;
      await writeSetting(_pcKey, _pin);
    }
    final music = await _save({'online': true, 'state': widgetState(api.pc.name, state), 'said': widgetSaid(said, DateTime.now())});
    if (!music) {
      _polls = 0;
    } else if (_polls++ % 10 == 0) {
      try {
        await _song(api);
      } on ApiError catch (_) {
        // The next poll says whether the PC is gone.
      }
    }
  }

  Future<void> offline() => _save({'online': false});

  /// The PC was forgotten, or it revoked this phone.
  Future<void> clear() {
    _pin = '';
    return _save({'online': true, 'state': '', 'song': '', 'said': ''});
  }

  /// A widget's button on the PC, or '' for news of it. What it returns is shown to the user.
  Future<String> act(Api api, String action) async {
    try {
      switch (action) {
        case '':
          final state = await api.state();
          final said = ((await api.voices(''))['voices'] as List? ?? []).cast<Map<String, dynamic>>().lastOrNull;
          if (await _save({'online': true, 'state': widgetState(api.pc.name, state), 'said': widgetSaid(said, DateTime.now())})) await _song(api);
          return '';
        case 'dark':
          // Which of the two buttons there is says how the screen is: dark-on or dark-off.
          final ids = _items(await api.section('power')).map((i) => '${i['id']}');
          final answer = await api.action('power', ids.firstWhere((id) => id.startsWith('dark-'), orElse: () => 'dark-on'), null);
          return '${answer['message'] ?? ''}';
        default:
          // The PC's switch flips what it last described, so it looks again first.
          if (action == 'pc-mute') await api.section('sound');
          await api.action('sound', action, null);
          await Future<void>.delayed(songSettles);
          await _song(api);
          return '';
      }
    } on ApiError catch (e) {
      if (e.status == 401) {
        await clear();
        return S.revoked;
      }
      if (e.status == 0) await offline();
      return action.isEmpty ? '' : (e.status == 0 ? S.offline : e.message);
    }
  }

  /// With the app closed: one [action] on the PC last shown in the app, and Android ends this.
  Future<void> alone(String action) async {
    var message = '';
    try {
      final pcs = await loadPcs();
      final pin = await readSetting(_pcKey);
      final pc = pcs.where((p) => p.pin == pin).firstOrNull ?? pcs.firstOrNull;
      if (pc != null) {
        message = await act(Api(pc), action);
      } else if (action.isNotEmpty) {
        message = S.widgetNoPc;
      }
    } finally {
      await channel.invokeMethod<void>('done', message);
    }
  }
}
