import 'dart:convert';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/home_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends Api {
  _FakeApi() : super(Pc(name: 'PC', hosts: [], port: 1, pin: 'a', token: ''));
  final asked = <String>[];
  var powerButton = 'dark-on';
  ApiError? fails;

  @override
  Future<Map<String, dynamic>> section(String id) async {
    asked.add(id);
    if (fails != null) throw fails!;
    return {
      'items': [
        if (id == 'power') {'t': 'button', 'id': powerButton} else {'t': 'row', 'label': 'Song', 'sub': 'Band', 'tone': 'ok'}
      ]
    };
  }

  @override
  Future<Map<String, dynamic>> action(String section, String id, int? arg) async {
    asked.add('$section/$id');
    if (fails != null) throw fails!;
    return {'message': 'done'};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final widgets = HomeWidgets.instance..songSettles = Duration.zero;
  late _FakeApi api;
  late List<Map<Object?, Object?>> saved;

  setUp(() {
    api = _FakeApi();
    saved = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(HomeWidgets.channel, (call) async {
      if (call.method == 'save') saved.add(call.arguments as Map);
      return true;
    });
  });

  test('widgetState: the plan and each session; a window without data is -1', () {
    final j = jsonDecode(widgetState('Desk', {
      'symbol': 'flame',
      'plan': {
        'session': {'percent': 42, 'reset': 'in 2 h'},
        'weekly': null,
      },
      'sessions': [
        {'id': 's1', 'name': 'Nova', 'folder': 'app', 'state': 'thinking'},
      ],
    })) as Map;
    expect(j['session'], {'percent': 42, 'reset': 'in 2 h'});
    expect(j['week'], {'percent': -1, 'reset': ''});
    expect(j['icon'], 'ic_stat_flame');
    expect((j['sessions'] as List).single, containsPair('id', 's1'));
    expect((jsonDecode(widgetState('Desk', {})) as Map)['sessions'], isEmpty);
  });

  test('widgetSong: the row of Sonido, and whether the PC is muted', () {
    final playing = jsonDecode(widgetSong({
      'items': [
        {'t': 'switch', 'id': 'pc-mute', 'on': true},
        {'t': 'row', 'label': 'Song', 'sub': 'Band', 'tone': 'ok'},
      ]
    })) as Map;
    expect(playing, {'title': 'Song', 'by': 'Band', 'playing': true, 'muted': true});
    final silent = jsonDecode(widgetSong({
      'items': [
        {'t': 'text', 'text': 'Nothing'},
      ]
    })) as Map;
    expect(silent['title'], '');
  });

  test('widgetSaid: the hour, with the day when it was not today', () {
    final now = DateTime(2026, 12, 22, 18);
    Object? time(DateTime at) =>
        (jsonDecode(widgetSaid({'at': at.toIso8601String(), 'name': 'Nova', 'text': 'Hi', 'session': 's'}, now)) as Map)['time'];
    expect(time(DateTime(2026, 12, 22, 9, 5)), '09:05');
    expect(time(DateTime(2026, 12, 20, 9, 5)), '20/12/2026 09:05');
    expect(widgetSaid(null, now), '');
  });

  test('the screen button presses whichever of the two the PC offers', () async {
    api.powerButton = 'dark-off';
    expect(await widgets.act(api, 'dark'), 'done');
    expect(api.asked, ['power', 'power/dark-off']);
  });

  test('mute looks at the PC before flipping it; the song is asked again after a button', () async {
    await widgets.act(api, 'pc-mute');
    expect(api.asked, ['sound', 'sound/pc-mute', 'sound']);
    expect(saved.single['song'], contains('Song'));
  });

  test('a PC that does not answer is marked offline and said; one that revoked the phone leaves nothing shown', () async {
    api.fails = ApiError(0, 'timeout');
    expect(await widgets.act(api, 'media-next'), isNotEmpty);
    expect(saved.single, {'online': false});
    api.fails = ApiError(401, 'not paired');
    await widgets.act(api, 'media-next');
    expect(saved.last, {'online': true, 'state': '', 'song': '', 'said': ''});
  });
}
