// The app's own client against the PC's real server. test\mobile-e2e.ps1 starts one on loopback, pairs, and runs this
// with CMX_SERVER="<port> <pin> <token>"; without it, skipped.
import 'dart:io';
import 'dart:typed_data';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/ears.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final server = Platform.environment['CMX_SERVER']?.split(' ');

  test('the app and the PC understand each other', () async {
    final [port, pin, token] = server!;
    Api api(String token) => Api(Pc(name: 'PC', hosts: ['127.0.0.1'], port: int.parse(port), pin: pin, token: token));
    final app = api(token);

    // Compressed (over 1 KB), one after another on the kept connection.
    final times = <int>[];
    for (var i = 0; i < 20; i++) {
      final watch = Stopwatch()..start();
      expect((await app.voices(''))['voices'], hasLength(21));
      times.add(watch.elapsedMilliseconds);
    }
    times.sort();
    printOnFailure('$times');
    expect(times[10], lessThan(150)); // the tray's timer would make it 500

    // Several at once, a body, and an error leave the connections good for the next.
    await Future.wait([for (var i = 0; i < 6; i++) app.voices('')]);
    await expectLater(app.prompt('none', 'ñandú'), throwsA(isA<ApiError>().having((e) => e.status, 'status', greaterThan(399))));
    expect((await app.voices(''))['voices'], hasLength(21));

    // The network changed: the next request opens another connection.
    app.disconnect();
    expect((await app.voices(''))['voices'], hasLength(21));

    expect((await app.listen().first).length, greaterThan(0));
    await expectLater(api('wrong').voices(''), throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)));
    app.disconnect();
  }, skip: server == null ? 'run by test\\mobile-e2e.ps1' : null);

  // A microphone in real time, 100 ms at a time: a voice of Windows, then quiet, until the pause ends it.
  final voice = Platform.environment['CMX_VOICE']; // "<language> <wav, 16 kHz mono>"
  test('the PC writes what is dictated to the phone', () async {
    final [port, pin, token] = server!;
    final app = Api(Pc(name: 'PC', hosts: ['127.0.0.1'], port: int.parse(port), pin: pin, token: token));
    final language = voice!.substring(0, 2);
    expect(await app.hearing(), contains(language));
    final seen = <String>[];
    final ears = Ears(app, language, onText: seen.add);
    var over = false;
    ears.result.whenComplete(() => over = true);
    final wav = File(voice.substring(3)).readAsBytesSync();
    for (var at = 44; !over && at < 44 + 32 * 30000; at += 3200) {
      ears.add(at + 3200 <= wav.length ? wav.sublist(at, at + 3200) : Uint8List(3200));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final heard = await ears.result;
    printOnFailure('$heard $seen');
    expect(heard.ok, isTrue);
    expect(heard.text.toLowerCase(), contains('login'));
    expect(seen.length, greaterThan(1), reason: 'as it is said, not only at the end');
    app.disconnect();
  }, skip: server == null || voice == null ? 'run by test\\mobile-e2e.ps1' : null);
}
