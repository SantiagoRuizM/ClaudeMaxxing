// The app drawn to PNGs in each of its states, with the PC of fake_pc.dart: only when asked for, to look at a change.
//   SHOTS=<folder> FLUTTER_FONTS=<flutter>/bin/cache/artifacts/material_fonts flutter test test/shots_test.dart
// EGGS=<json with /eggs by color> draws the real icons; LIGHT=1, in light.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:claudemaxxing/link.dart' show Json;
import 'package:claudemaxxing/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pc.dart';

final _out = Platform.environment['SHOTS'];
final _key = GlobalKey();

Future<void> _fonts() async {
  final folder = Platform.environment['FLUTTER_FONTS']!;
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final w in ['regular', 'medium', 'bold', 'italic', 'light']) {
    roboto.addFont(f('$folder/roboto-$w.ttf'));
  }
  await roboto.load();
  await (FontLoader('monospace')..addFont(f('$folder/roboto-regular.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(f('$folder/materialicons-regular.otf'))).load();
}

Future<void> _settle(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  await _settle(tester);
  await tester.runAsync(() async {
    final image = await (_key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('shots', skip: _out == null, (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 64, bottom: 40);
    tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 40);
    tester.platformDispatcher.localeTestValue = const Locale('es', 'CO');
    tester.platformDispatcher.platformBrightnessTestValue = Platform.environment['LIGHT'] == '1' ? Brightness.light : Brightness.dark;
    final dir = Directory.systemTemp.createTempSync('cmx-shots-');
    await tester.runAsync(_fonts);
    final pc = FakePc();
    final eggs = Platform.environment['EGGS'];
    if (eggs != null) pc.eggs = jsonDecode(File(eggs).readAsStringSync()) as Json;
    HttpOverrides.global = pc;
    FakePc.mockChannels(dir, {'pcs': jsonEncode([FakePc.pc.toJson()]), 'notificationsPermissionRequested': 'true'});
    debugDisableShadows = false;
    Future<void> tab(String name) async {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(name)));
      await tester.pump();
    }

    // The connection's phases go by the real clock.
    Future<void> clock(int seconds) async {
      for (var i = 0; i < seconds; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await tester.pumpWidget(RepaintBoundary(key: _key, child: const ClaudeMaxxingApp()));
    await _shot(tester, '01-sesiones');
    pc.sessions[0]['state'] = 'idle';
    await tester.pump(const Duration(seconds: 3));
    await _shot(tester, '02-te-espera');
    await tab('Sonido');
    await _shot(tester, '03-sonido');
    await tab('PC');
    await _shot(tester, '04-pc');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
    await _shot(tester, '05-pc-fin');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
    await _settle(tester);
    pc.shutdown = 48;
    await tester.pump(const Duration(seconds: 3));
    await _shot(tester, '06-apagando');
    pc.shutdown = null;
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('ESTUDIO').hitTestable().first);
    await _shot(tester, '07-mis-pcs');
    await tester.tapAt(const Offset(200, 60));
    await _settle(tester);
    await tester.tap(find.text('Claude Code'));
    await _shot(tester, '08-seccion');
    await tester.pageBack();
    await _settle(tester);
    await tab('Sesiones');
    await tester.tap(find.textContaining('Emilio').first);
    await _shot(tester, '09-sesion');
    await tester.enterText(find.byType(TextField).first, 'Muestra "Fondos insuficientes" y sugiere otra tarjeta');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await _shot(tester, '10-enviado');
    await tester.tap(find.byIcon(Icons.more_horiz));
    await _shot(tester, '11-opciones');
    await tester.tap(find.text('Detalles'));
    await _shot(tester, '12-detalles');
    await tester.tapAt(const Offset(200, 60));
    await _settle(tester);
    pc.up = false;
    await clock(7);
    await _shot(tester, '13-sesion-reconectando');
    await tester.pageBack();
    await _shot(tester, '14-reconectando');
    await clock(8);
    await _shot(tester, '15-sin-conexion');
    pc.up = true;
    await tester.tap(find.text('Reintentar ahora'));
    await _shot(tester, '16-de-vuelta');
    pc.sessions = [];
    await tester.pump(const Duration(seconds: 3));
    await _shot(tester, '17-sin-sesiones');
    debugDisableShadows = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  });
}
