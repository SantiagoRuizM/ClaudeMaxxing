// The home screen widgets (Widgets.kt draws them): what they show. The app feeds them while it runs; with it closed,
// Android runs widgetMain (main.dart) every half hour and on each tap of their arrow.
import 'dart:convert';

import 'package:flutter/services.dart';

import 'api.dart';
import 'eggs.dart';
import 'logic.dart';
import 'notify.dart';
import 'session.dart' show stateLabel;
import 'store.dart';
import 'strings.dart';

List<Map<String, dynamic>> _sessions(Map<String, dynamic> state) => (state['sessions'] as List? ?? const []).cast<Map<String, dynamic>>();
String _symbol(Map<String, dynamic> state) => '${state['symbol'] ?? 'egg'}';

/// What the widgets show of the PC's /state, in the words of the Sessions tab; [unseen] are the sessions that wait for
/// the person.
String widgetState(String pc, Map<String, dynamic> state, Set<String> unseen) {
  final plan = state['plan'] as Map? ?? {};
  Map<String, Object> window(Object? w) =>
      {'percent': (w is Map ? w['percent'] as num? : null)?.toInt() ?? -1, 'reset': w is Map ? '${w['reset'] ?? ''}' : ''};
  return jsonEncode({
    'pc': pc,
    'session': window(plan['session']),
    'week': window(plan['weekly']),
    'icon': statusIcon(_symbol(state)),
    'sessions': [
      for (final s in _sessions(state))
        {
          'id': '${s['id']}',
          'name': '${s['name']}',
          'role': '${s['role'] ?? ''}',
          'folder': '${s['folder']}',
          'state': unseen.contains('${s['id']}') ? 'waiting' : '${s['state']}',
          'label': unseen.contains('${s['id']}') ? S.waiting : stateLabel('${s['state']}'),
          'egg': EggCache.fileName(_symbol(state), '${s['color']}'),
        }
    ],
  });
}

class HomeWidgets {
  HomeWidgets._();
  static final instance = HomeWidgets._();
  static const channel = MethodChannel('claudemaxxing/widgets');
  static const _pcKey = 'widgetPc';

  String _pin = '';

  /// From the app's start: [api] is the PC on screen, and [open] goes to the session tapped.
  Future<void> attach(Api Function() api, Future<void> Function(String session) open) async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'refresh') await refresh(api());
      if (call.method == 'open') await open('${call.arguments}');
      return null;
    });
    try {
      final session = await channel.invokeMethod<String>('pending');
      if (session != null) await open(session);
    } on MissingPluginException {
      // Tests, and platforms without these widgets.
    }
  }

  void detach() => channel.setMethodCallHandler(null);

  Future<void> _save(Map<String, Object> parts) async {
    try {
      await channel.invokeMethod<void>('save', parts);
    } on MissingPluginException {
      // As in attach.
    }
  }

  /// The app's poll, every 3 seconds: Widgets.kt redraws only what changed.
  Future<void> feed(Api api, Map<String, dynamic> state, Set<String> unseen) async {
    if (_pin != api.pc.pin) {
      _pin = api.pc.pin;
      await writeSetting(_pcKey, _pin);
    }
    await _save({'online': true, 'state': widgetState(api.pc.name, state, unseen)});
  }

  Future<void> offline() => _save({'online': false});

  /// The PC was forgotten, or it revoked this phone.
  Future<void> clear() {
    _pin = '';
    return _save({'online': true, 'state': ''});
  }

  /// News of the PC, for a widget.
  Future<void> refresh(Api api) async {
    try {
      final state = await api.state();
      final shown = await channel.invokeMethod<String>('shown') ?? '';
      final before = shown.isEmpty ? const <Map<String, dynamic>>[] : _sessions(jsonDecode(shown) as Map<String, dynamic>);
      final waited = {for (final s in before) if (s['state'] == 'waiting') '${s['id']}'};
      await _save({'online': true, 'state': widgetState(api.pc.name, state, unseenAfter(waited, before, _sessions(state), null))});
      // The symbols the phone doesn't have yet, where Widgets.kt looks for them.
      EggCache.use(api.pc.pin, _symbol(state));
      await Future.wait([for (final color in {for (final s in _sessions(state)) '${s['color']}'}) EggCache.of(api, color).then((_) {}, onError: (_) {})]);
    } on ApiError catch (e) {
      if (e.status == 401) await clear();
      if (e.status == 0) await offline();
    }
  }

  /// With the app closed: news of the PC last shown in the app, and Android ends this.
  Future<void> alone() async {
    try {
      final pcs = await loadPcs();
      final pin = await readSetting(_pcKey);
      final pc = pcs.where((p) => p.pin == pin).firstOrNull ?? pcs.firstOrNull;
      if (pc != null) await refresh(Api(pc));
    } finally {
      await channel.invokeMethod<void>('done');
    }
  }
}
