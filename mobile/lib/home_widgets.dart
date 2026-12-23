// The home screen widgets (Widgets.kt draws them): what they show. The app feeds them while it runs; with it closed,
// Android runs widgetMain (main.dart) every half hour and on each tap of their arrow.
import 'dart:convert';

import 'package:flutter/services.dart';

import 'api.dart';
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
  Future<void> feed(Api api, Map<String, dynamic> state) async {
    if (_pin != api.pc.pin) {
      _pin = api.pc.pin;
      await writeSetting(_pcKey, _pin);
    }
    await _save({'online': true, 'state': widgetState(api.pc.name, state)});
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
      await _save({'online': true, 'state': widgetState(api.pc.name, await api.state())});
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
