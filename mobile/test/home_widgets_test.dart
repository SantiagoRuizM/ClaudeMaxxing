import 'dart:convert';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/home_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends Api {
  _FakeApi() : super(Pc(name: 'PC', hosts: [], port: 1, pin: 'a', token: ''));
  ApiError? fails;

  @override
  Future<Map<String, dynamic>> state({bool refresh = false}) async {
    if (fails != null) throw fails!;
    return {};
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
        {'id': 's1', 'name': 'Nova', 'folder': 'app', 'state': 'thinking'},
      ],
    })) as Map;
    expect(j['session'], {'percent': 42, 'reset': 'in 2 h'});
    expect(j['week'], {'percent': 18, 'reset': 'in 3 d'});
    expect(j['icon'], 'ic_stat_flame');
    expect((j['sessions'] as List).single, containsPair('id', 's1'));
    final empty = jsonDecode(widgetState('Desk', {})) as Map;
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
    expect(saved.last, {'online': true, 'state': widgetState('PC', {})});
    api.fails = ApiError(0, 'timeout');
    await HomeWidgets.instance.refresh(api);
    expect(saved.last, {'online': false});
    api.fails = ApiError(401, 'not paired');
    await HomeWidgets.instance.refresh(api);
    expect(saved.last, {'online': true, 'state': ''});
  });
}
