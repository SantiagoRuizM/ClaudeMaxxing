import 'dart:async';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/call.dart';
import 'package:claudemaxxing/dictate.dart';
import 'package:claudemaxxing/ears.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends Api {
  _FakeApi() : super(Pc(name: 'PC', hosts: [], port: 1, pin: '', token: ''));
  final dictated = <String>[];
  final traces = <String>[];
  var hears = <String>[];
  var pieces = 0;

  @override
  Future<List<String>> hearing() async => hears;

  @override
  Future<Map<String, dynamic>> hear(String id, int number, String language, List<int> pcm, {bool last = false}) async {
    pieces++;
    return {'said': last ? 'revisa el login' : '', 'open': last ? '' : 'revisa', 'quiet': last ? 0 : 3000, 'done': last, 'error': ''};
  }

  var confirmed = 0;
  var jobs = <Map<String, dynamic>>[];

  @override
  Future<String> dictate(String text) async {
    dictated.add(text);
    return 'd1';
  }

  @override
  Future<Map<String, dynamic>> dictation(String id) async => jobs.length > 1 ? jobs.removeAt(0) : jobs.first;

  @override
  Future<void> dictateTrace(String text) async => traces.add(text);

  @override
  Future<void> confirmDictation(String id) async {
    confirmed++;
    jobs = [
      {'state': 'done', 'kind': 'whatsapp', 'name': 'Ana', 'text': '', 'message': ''}
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final dictation = Dictation.instance..pollEvery = Duration.zero;
  late _FakeApi api;
  late List<MethodCall> native;

  Future<void> event(String method, [Object? args]) async {
    await messenger.handlePlatformMessage(Call.channel.name, const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)), (_) {});
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> button(String name) => event('button', {'name': name});
  String lastSaid() => '${(native.lastWhere((c) => c.method == 'say').arguments as Map)['text']}';

  setUp(() async {
    api = _FakeApi();
    native = [];
    messenger.setMockMethodCallHandler(Call.channel, (c) async {
      native.add(c);
      return c.method == 'start' ? true : null;
    });
    await dictation.hold(api);
    await event('ready');
    expect(native.last.method, 'listen');
    expect(native.last.arguments, {'pc': false}, reason: "this PC doesn't hear");
  });

  tearDown(() => event('hangup'));

  test('what was said goes to the PC, and it is over once it is sent', () async {
    api.jobs = [
      {'state': 'routing'},
      {'state': 'done', 'kind': 'session', 'name': 'Mateo'}
    ];
    await event('heard', {'ok': true, 'text': ' revisa el login '});
    expect(api.dictated, ['revisa el login']);
    expect(lastSaid(), contains('Mateo'));
    expect(dictation.active, isTrue, reason: 'still saying it');
    await event('said', {'ok': true});
    expect(dictation.active, isFalse);
    expect(native.last.method, 'stop');
  });

  test('the PC writes it when it can: the microphone goes there, and its words come back to the service', () async {
    await event('hangup');
    Ears.every = Duration.zero;
    api.hears = ['en'];
    await dictation.hold(api);
    await event('ready');
    expect(native.last.arguments, {'pc': true});
    await event('audio', Uint8List(3200));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(native.last.method, 'listened');
    expect(native.last.arguments, {'ok': true, 'text': 'revisa el login'});
    expect(api.pieces, greaterThan(1));
  });

  test('a WhatsApp is sent only with a press after hearing its chat and text whole', () async {
    api.jobs = [
      {'state': 'confirm', 'kind': 'whatsapp', 'name': 'Ana', 'text': 'llego tarde'}
    ];
    await event('heard', {'ok': true, 'text': 'dile a Ana que llego tarde'});
    expect(lastSaid(), allOf(contains('Ana'), contains('llego tarde')));
    await button('primary');
    expect(api.confirmed, 0, reason: 'not heard yet');
    await event('said', {'ok': true});
    await button('primary');
    expect(api.confirmed, 1);
    await event('said', {'ok': true});
    expect(dictation.active, isFalse);
  });

  test('what was said is not repeated, and how the microphone went is told to the PC, also once it is over', () async {
    api.jobs = [
      {'state': 'routing'}
    ];
    unawaited(event('heard', {'ok': true, 'text': 'revisa el login'}));
    await Future<void>.delayed(Duration.zero);
    expect(native.where((c) => c.method == 'say'), isEmpty);
    await event('hangup');
    await event('trace', '1.2s ready; ');
    expect(api.traces, ['1.2s ready; ']);
  });

  test('next says it again instead of sending it', () async {
    api.jobs = [
      {'state': 'confirm', 'kind': 'whatsapp', 'name': 'Ana', 'text': 'llego tarde'}
    ];
    await event('heard', {'ok': true, 'text': 'dile a Ana que llego tarde'});
    await event('said', {'ok': true});
    await button('talk');
    expect(native.last.method, 'listen');
    expect(api.confirmed, 0);
  });

  test('nothing heard, nothing sent; holding again ends what is being said', () async {
    await dictation.hold(api);
    expect(native.last.method, 'finish');
    await event('heard', {'ok': true, 'text': ''});
    expect(api.dictated, isEmpty);
    await event('said', {'ok': true});
    expect(dictation.active, isFalse);
  });
}
