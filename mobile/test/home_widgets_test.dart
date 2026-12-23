import 'dart:convert';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/home_widgets.dart';
import 'package:claudemaxxing/strings.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends Api {
  _FakeApi() : super(Pc(name: 'PC', hosts: [], port: 1, pin: 'a', token: ''));
  ApiError? fails;
  Map<String, dynamic> now = {};
  final eggsAsked = <String>[];

  @override
  Future<Map<String, dynamic>> state({bool refresh = false}) async {
    if (fails != null) throw fails!;
    return now;
  }

  @override
  Future<Map<String, dynamic>> eggs(String color, [String? symbol]) async {
    eggsAsked.add(color);
    throw ApiError(0, 'timeout');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('widgetState: the plan and each session; a window without data is -1', () {
    final j = jsonDecode(widgetState('Desk', {
      'symbol': 'flame',
      'plan': {
        'session': {'percent': 42, 'reset': 'in 2 h'},
        'weekly': {'percent': 18, 'reset': 'in 3 d'},
      },
      'sessions': [
        {'id': 's1', 'name': 'Nova', 'role': 'web', 'folder': 'app', 'state': 'thinking', 'color': '#D97757'},
        {'id': 's2', 'name': 'Luna', 'folder': 'api', 'state': 'idle', 'color': '#16A34A'},
      ],
    }, {'s2'})) as Map;
    expect(j['session'], {'percent': 42, 'reset': 'in 2 h'});
    expect(j['week'], {'percent': 18, 'reset': 'in 3 d'});
    expect(j['icon'], 'ic_stat_flame');
    expect(j['sessions'], [
      {'id': 's1', 'name': 'Nova', 'role': 'web', 'folder': 'app', 'state': 'thinking', 'label': S.thinking, 'egg': 'egg-flame-D97757.json'},
      {'id': 's2', 'name': 'Luna', 'role': '', 'folder': 'api', 'state': 'waiting', 'label': S.waiting, 'egg': 'egg-flame-16A34A.json'},
    ]);
    final empty = jsonDecode(widgetState('Desk', {}, {})) as Map;
    expect(empty['week'], {'percent': -1, 'reset': ''});
    expect(empty['sessions'], isEmpty);
  });

  test('refresh: a PC that does not answer is marked offline; one that revoked the phone leaves nothing shown', () async {
    final saved = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HomeWidgets.channel, (call) async {
      saved.add(call.arguments);
      return null;
    });
    final api = _FakeApi();
    await HomeWidgets.instance.refresh(api);
    expect(saved.last, {'online': true, 'state': widgetState('PC', {}, {})});
    api.fails = ApiError(0, 'timeout');
    await HomeWidgets.instance.refresh(api);
    expect(saved.last, {'online': false});
    api.fails = ApiError(401, 'not paired');
    await HomeWidgets.instance.refresh(api);
    expect(saved.last, {'online': true, 'state': ''});
  });

  test('refresh, with the app closed: a session that ended its turn since the last news waits for the person, until it works again', () async {
    var shown = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HomeWidgets.channel, (call) async {
      if (call.method == 'save') shown = (call.arguments as Map)['state'] as String;
      return call.method == 'shown' ? shown : null;
    });
    final api = _FakeApi();
    Future<Object?> after(String state) async {
      api.now = {
        'sessions': [
          {'id': 's1', 'name': 'Nova', 'folder': 'app', 'state': state, 'color': '#D97757'},
        ],
      };
      await HomeWidgets.instance.refresh(api);
      return ((jsonDecode(shown) as Map)['sessions'] as List).single['state'];
    }

    expect(await after('idle'), 'idle');
    expect(await after('thinking'), 'thinking');
    expect(await after('idle'), 'waiting');
    expect(await after('idle'), 'waiting');
    expect(await after('speaking'), 'speaking');
    expect(api.eggsAsked, contains('#D97757'));
  });
}
