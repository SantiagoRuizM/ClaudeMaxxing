// The whole app against the PC of fake_pc.dart: its tabs, a message, the sound, and the connection lost and back.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/home_widgets.dart';
import 'package:claudemaxxing/link.dart';
import 'package:claudemaxxing/main.dart';
import 'package:claudemaxxing/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pc.dart';

void main() {
  late FakePc pc;
  late Directory dir;

  // The home screen widgets: what they were given, and the session tapped in one that opened the app.
  late List<Map<Object?, Object?>> widgets;
  late Map<String, String> stored;
  String? tapped;

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.localeTestValue = const Locale('es');
    addTearDown(tester.view.reset);
    dir = Directory.systemTemp.createTempSync('cmx-app-');
    HttpOverrides.global = pc;
    stored = {'pcs': jsonEncode([FakePc.pc.toJson()]), 'notificationsPermissionRequested': 'true'};
    FakePc.mockChannels(dir, stored);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(HomeWidgets.channel, (call) async {
      if (call.method == 'save') widgets.add(call.arguments as Map);
      return call.method == 'pending' ? tapped : null;
    });
    await tester.pumpWidget(const ClaudeMaxxingApp());
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
    HttpOverrides.global = null;
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(name)));
    await settle(tester, 2);
  }

  setUp(() {
    pc = FakePc();
    widgets = [];
    tapped = null;
  });

  testWidgets('a session tapped in a widget opens its chat, and the PC feeds the widgets', (tester) async {
    tapped = '${pc.sessions[1]['id']}';
    await open(tester);
    await settle(tester);
    expect(tester.widget<SessionScreen>(find.byType(SessionScreen)).id, tapped);
    expect(widgets.last['online'], isTrue);
    expect(widgets.last['state'], allOf(contains('"percent":68'), contains('Renata')));
    await close(tester);
  });

  testWidgets('a message shows at once and the transcript takes its place', (tester) async {
    await open(tester);
    expect(find.textContaining('Conectado'), findsWidgets);
    // Every chat is read beforehand, so it opens drawn.
    await settle(tester);
    expect(pc.requests.where((r) => r == 'GET /messages'), hasLength(3));
    await tester.tap(find.textContaining('Emilio').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Perfecto, ¿y si no tiene fondos?'), findsOneWidget);
    await settle(tester);  // the page stops moving

    await tester.enterText(find.byType(TextField), 'Dilo claro');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
    expect(find.text('Dilo claro'), findsOneWidget);
    await settle(tester);
    pc.later.add({'role': 'user', 'text': 'Dilo claro', 'at': DateTime.now().toUtc().toIso8601String()});
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('Dilo claro'), findsOneWidget);
    expect(pc.requests, contains('POST /prompt'));

    // Not sent: it goes back to the box.
    pc.up = false;
    await tester.enterText(find.byType(TextField), 'Sin red');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Sin red');
    await close(tester);
  });

  Future<void> chat(WidgetTester tester, String name) async {
    await tester.tap(find.textContaining(name).first);
    await settle(tester);
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await settle(tester);
  }

  String box(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('a message the PC did not confirm stays in the chat, not in the box: sent again, it would be there twice', (tester) async {
    await open(tester);
    await chat(tester, 'Emilio');
    pc.cut = '/prompt';
    await send(tester, 'Borra la rama');
    expect(box(tester), '');
    expect(find.text('Borra la rama'), findsOneWidget);
    expect(find.textContaining('no confirmó'), findsOneWidget);
    pc.later.add({'role': 'user', 'text': 'Borra la rama', 'at': DateTime.now().toUtc().toIso8601String()});
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('Borra la rama'), findsOneWidget);
    expect(find.byIcon(Icons.schedule), findsNothing);
    expect(pc.requests.where((r) => r == 'POST /prompt'), hasLength(1));

    // The number of a menu's option: the transcript never has it.
    for (final lost in [false, true]) {
      pc.cut = lost ? '/prompt' : null;
      await tester.pump(const Duration(seconds: 5)); // the notice, over the button
      await settle(tester);
      await send(tester, '1');
      expect(find.text('1'), findsNothing);
      expect(find.textContaining('no confirmó'), lost ? findsOneWidget : findsNothing);
      expect(box(tester), '');
    }
    // Nor a command, but its text is not lost.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await send(tester, '/compact guarda las rutas');
    expect(box(tester), '/compact guarda las rutas');
    await close(tester);
  });

  testWidgets('a chat survives an answer without sessions, and its draft a /clear', (tester) async {
    await open(tester);
    await chat(tester, 'Emilio');
    await tester.enterText(find.byType(TextField), 'A medio escribir');
    final all = pc.sessions;
    pc.sessions = [];
    final asked = pc.requests.where((r) => r == 'GET /state').length;
    while (pc.requests.where((r) => r == 'GET /state').length == asked) {
      await settle(tester, 1);
    }
    pc.sessions = [{...all[0], 'id': '00000009-0000-4000-8000-000000000000'}, ...all.skip(1)];
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(box(tester), 'A medio escribir');

    // Another project, opened in the place of the one closed.
    pc.sessions = [{...all[0], 'id': '00000008-0000-4000-8000-000000000000', 'dir': r'C:\proyectos\otra'}, ...all.skip(1)];
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(box(tester), '');

    // Closed for good.
    pc.sessions = [];
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
    }
    expect(find.byType(SessionScreen), findsNothing);
    await close(tester);
  });

  testWidgets('the shutdown: its card goes only when the PC has cancelled it', (tester) async {
    pc.shutdown = 50;
    await open(tester);
    final cancel = find.text('Cancelar el apagado').hitTestable();
    pc.up = false;
    await tester.tap(cancel);
    await settle(tester);
    expect(find.text('El PC no respondió. Inténtalo otra vez.'), findsOneWidget);
    expect(cancel, findsOneWidget);
    pc.up = true;
    await tester.tap(cancel);
    await settle(tester);
    expect(pc.shutdown, isNull);
    expect(cancel, findsNothing);
    await close(tester);
  });

  testWidgets('a PC forgotten leaves nothing of it on the phone', (tester) async {
    await open(tester);
    final voice = Directory('${dir.path}/voices/${FakePc.pc.pin.substring(0, 16)}')..createSync(recursive: true);
    File('${voice.path}/nota.mp3').writeAsStringSync('x');
    List<String> kept() => [for (final f in dir.listSync()) if (f.path.contains('state-')) f.path, if (voice.existsSync()) voice.path];
    await tester.tap(find.textContaining('Conectado').first);
    await settle(tester);
    expect(kept(), hasLength(2));
    await tester.tap(find.text('Olvidar este PC').last);
    await settle(tester);
    await tester.tap(find.text('Olvidar este PC').last);
    await settle(tester, 12);
    expect(find.byType(NavigationBar), findsNothing);
    expect(kept(), isEmpty);
    await close(tester);
  });

  testWidgets('a message never confirmed goes back to the box after a while', (tester) async {
    await open(tester);
    await close(tester);
    HttpOverrides.global = pc;
    final chat = Chat(Api(FakePc.pc), 's');
    await tester.runAsync(chat.poll);
    Json sent(String text, int minutes) =>
        {'role': 'user', 'text': text, 'at': DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toIso8601String(), 'pending': true, 'doubt': text};
    chat.outbox = [sent('vieja', 11), sent('nueva', 1)];
    chat.input.text = 'otra cosa';
    pc.later.add({'role': 'assistant', 'text': 'Listo', 'at': DateTime.now().toUtc().toIso8601String()});
    await tester.runAsync(chat.poll);
    expect([for (final o in chat.outbox) o['text']], ['nueva']);
    expect(chat.input.text, 'vieja\notra cosa');
    chat.dispose();
    HttpOverrides.global = null;
  });

  testWidgets('the state kept from before is not news: nothing rings for it', (tester) async {
    await open(tester);
    await close(tester);
    HttpOverrides.global = pc;
    final link = PcLink(FakePc.pc);
    final before = <Json?>[];
    link.onState = (was, _) => before.add(was);
    pc.up = false;
    link.start();
    await settle(tester);
    expect(link.state, isNotNull, reason: 'the one on disk');
    expect(before, isEmpty);
    pc.up = true;
    unawaited(link.retry());
    await settle(tester);
    expect(before, [null]);
    link.dispose();
    HttpOverrides.global = null;
  });

  testWidgets('the sound: the switch moves at once and the PC gets it', (tester) async {
    await open(tester);
    await tab(tester, 'Sonido');
    expect(find.text('Weightless'), findsOneWidget);
    await tester.tap(find.text('Silenciar el PC'));
    await tester.pump();
    expect(find.text('Altavoces apagados'), findsOneWidget);
    await settle(tester);
    expect(pc.muted, isTrue);
    expect(pc.actions.single, {'section': 'sound', 'id': 'pc-mute', 'arg': 1});

    // Pressed again because the answer was lost, it asks for the same.
    pc.muted = false;
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    pc.cut = '/action';
    await tester.tap(find.text('Silenciar el PC'));
    await settle(tester, 2);
    pc.cut = null;
    expect(pc.muted, isTrue);
    await tester.tap(find.text('Silenciar el PC'));
    await settle(tester);
    expect(pc.actions.last['arg'], pc.muted ? 1 : 0);
    await close(tester);
  });

  testWidgets('an older PC keeps its sections, with no player', (tester) async {
    pc.old = true;
    await open(tester);
    await tab(tester, 'Sonido');
    expect(find.text('Weightless'), findsNothing);
    expect(find.text('Música y altavoces'), findsOneWidget);
    await tab(tester, 'PC');
    expect(find.text('Energía'), findsOneWidget);
    expect(find.text('Oscurecer'), findsNothing);
    await close(tester);
  });

  testWidgets('Tailscale off on the phone: the app says so and turns it on', (tester) async {
    pc.hosts = ['192.168.1.35', '100.101.102.103'];
    await open(tester);
    await settle(tester);
    // The PC's addresses of now are saved for the next time.
    expect(((jsonDecode(stored['pcs']!) as List).single as Map)['hosts'], ['192.168.1.35', '100.101.102.103', '192.168.1.20']);

    var works = false;
    final asked = <String>[];
    final phone = <String, Object>{'net': 'cellular', 'internet': true, 'tailscale': false};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('claudemaxxing/net'), (call) async {
      if (call.method != 'watch') asked.add(call.method);
      if (call.method == 'tailscaleOn' && works) pc.up = phone['tailscale'] = true;
      return call.method == 'watch' ? phone : true;
    });
    Future<void> lose() async {
      pc.up = phone['tailscale'] = false;
      for (var i = 0; i < 7; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pump(const Duration(seconds: 1));
      }
      await settle(tester);
      expect(find.text('Tailscale está apagado en tu celular').hitTestable(), findsOneWidget);
      expect(find.text('Con internet').hitTestable(), findsOneWidget);
      expect(find.text('Sin comprobar').hitTestable(), findsOneWidget);
    }

    // It does not turn on: then it is opened.
    await lose();
    await tester.tap(find.text('Encender Tailscale').hitTestable());
    await tester.pump();
    expect(find.text('Encendiendo…').hitTestable(), findsOneWidget);
    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(find.text('No pude encender Tailscale').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Abrir Tailscale').hitTestable());
    await tester.pump();
    expect(asked, ['tailscaleOn', 'tailscale']);

    // The same phase, with another reason.
    phone['net'] = 'none';
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('Tu celular no tiene red').hitTestable(), findsOneWidget);
    phone.addAll({'net': 'cellular', 'internet': false});
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('Tu celular no tiene internet').hitTestable(), findsOneWidget);
    phone['internet'] = true;

    // Turned on there, the app connects on its own.
    pc.up = phone['tailscale'] = true;
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.textContaining('Tailscale'), findsNothing);
    expect(find.textContaining('Conectado'), findsWidgets);

    works = true;
    await lose();
    await tester.tap(find.text('Encender Tailscale').hitTestable());
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.textContaining('Tailscale'), findsNothing);
    expect(find.textContaining('Conectado'), findsWidgets);
    await close(tester);
  });

  testWidgets('the connection lost and back', (tester) async {
    await open(tester);
    pc.up = false;
    // Real time: the phases go by the clock.
    for (var i = 0; i < 7; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('Reconectando'), findsWidgets);
    expect(find.text('ESTUDIO no responde'), findsNothing);
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('ESTUDIO no responde').hitTestable(), findsOneWidget);
    expect(widgets.last, {'online': false});
    // What it had is still there to read.
    expect(find.textContaining('Emilio'), findsWidgets);
    pc.up = true;
    await tester.tap(find.text('Reintentar ahora').hitTestable());
    await settle(tester);
    expect(find.text('ESTUDIO no responde'), findsNothing);
    expect(find.textContaining('Conectado de nuevo'), findsWidgets);
    expect(widgets.last['online'], isTrue);
    await close(tester);
  });
}
