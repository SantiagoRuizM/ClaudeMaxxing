// The whole app against the PC of fake_pc.dart: its tabs, a message, the sound, and the connection lost and back.
import 'dart:convert';
import 'dart:io';

import 'package:claudemaxxing/home_widgets.dart';
import 'package:claudemaxxing/main.dart';
import 'package:claudemaxxing/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pc.dart';

void main() {
  late FakePc pc;

  // The home screen widgets: what they were given, and the session tapped in one that opened the app.
  late List<Map<Object?, Object?>> widgets;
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
    final dir = Directory.systemTemp.createTempSync('cmx-app-');
    HttpOverrides.global = pc;
    FakePc.mockChannels(dir, {'pcs': jsonEncode([FakePc.pc.toJson()]), 'notificationsPermissionRequested': 'true'});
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
    pc.later.add({'role': 'user', 'text': 'Dilo claro', 'at': '2026-12-20T15:06:00Z'});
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

  testWidgets('the sound: the switch moves at once and the PC gets it', (tester) async {
    await open(tester);
    await tab(tester, 'Sonido');
    expect(find.text('Weightless'), findsOneWidget);
    await tester.tap(find.text('Silenciar el PC'));
    await tester.pump();
    expect(find.text('Altavoces apagados'), findsOneWidget);
    await settle(tester);
    expect(pc.muted, isTrue);
    expect(pc.actions.single, {'section': 'sound', 'id': 'pc-mute', 'arg': null});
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
