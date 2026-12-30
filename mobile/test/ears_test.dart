import 'dart:typed_data';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/ears.dart';
import 'package:claudemaxxing/logic.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Piece = ({int number, int bytes, bool last});

class _FakeApi extends Api {
  _FakeApi(this.answer) : super(Pc(name: 'PC', hosts: [], port: 1, pin: '', token: ''));
  final Map<String, dynamic> Function(_Piece piece, int asked) answer;
  final pieces = <_Piece>[];

  @override
  Future<Map<String, dynamic>> hear(String id, int number, String language, List<int> pcm, {bool last = false}) async {
    pieces.add((number: number, bytes: pcm.length, last: last));
    return answer(pieces.last, pieces.length);
  }
}

Map<String, dynamic> _written(String said, {String open = '', int quiet = 0, bool done = false, String error = ''}) =>
    {'said': said, 'open': open, 'quiet': quiet, 'done': done, 'error': error};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Ears.every = Duration.zero);

  test('the text comes as it is said, and a pause ends it', () async {
    final seen = <String>[];
    final api = _FakeApi((piece, asked) => piece.last
        ? _written('revisa el login', done: asked > 4)
        : asked == 1
            ? _written('', open: 'revisa el')
            : _written('revisa el', open: 'login', quiet: 2500));
    final ears = Ears(api, 'es', onText: seen.add)..add(Uint8List(3200));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    ears.add(Uint8List(3200));
    expect(await ears.result, (ok: true, text: 'revisa el login'));
    expect(seen, ['revisa el', 'revisa el login']);
    expect(api.pieces.map((p) => p.number), List.generate(api.pieces.length, (i) => i));
    expect(api.pieces.where((p) => p.last).length, greaterThan(1), reason: 'asked again until the PC wrote the end');
  });

  test('a lost answer sends the same piece again, whole', () async {
    final api = _FakeApi((piece, asked) => asked == 1 ? throw ApiError(0, 'lost', sent: true) : _written('hola', done: piece.last));
    final ears = Ears(api, 'es')..add(Uint8List(6400));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    ears.finish();
    expect(await ears.result, (ok: true, text: 'hola'));
    expect(api.pieces.take(2), [(number: 0, bytes: 6400, last: false), (number: 0, bytes: 6400, last: false)]);
  });

  test('half a sentence is never taken as whole: the PC gone, or the tray started again', () async {
    for (final status in [0, 410]) {
      final api = _FakeApi((piece, asked) => asked == 1 ? _written('borra', open: 'el') : throw ApiError(status, 'gone'));
      final ears = Ears(api, 'es')..add(Uint8List(3200));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ears.add(Uint8List(3200));
      expect(await ears.result, (ok: false, text: 'borra el'));
    }
  });

  test('when a dictation is over', () {
    expect(doneTalking(words: true, quietMs: 1500, heardMs: 5000), isFalse, reason: 'taking a breath');
    expect(doneTalking(words: true, quietMs: 2500, heardMs: 5000), isTrue);
    expect(doneTalking(words: false, quietMs: 5000, heardMs: 5000), isFalse, reason: 'still thinking what to say');
    expect(doneTalking(words: false, quietMs: 9000, heardMs: 9000), isTrue);
    expect(doneTalking(words: true, quietMs: 0, heardMs: 200000), isTrue, reason: 'a radio next to the phone');
  });
}
