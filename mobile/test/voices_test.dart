import 'package:claudemaxxing/voices.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('isFresh: only a note said in the last 2 minutes is spoken on arrival', () {
    final now = DateTime.parse('2026-12-16T10:05:00-05:00');
    expect(isFresh('2026-12-16T10:04:10-05:00', now), isTrue);
    expect(isFresh('2026-12-16T15:04:30+00:00', now), isTrue, reason: 'the same moment in another offset');
    expect(isFresh('2026-12-16T09:50:00-05:00', now), isFalse, reason: 'backlog after a while offline');
    expect(isFresh('', now), isFalse);
  });

  test('keepsNote: a note goes when its session closes, an hour after it was said at the earliest', () {
    final now = DateTime.parse('2026-12-16T10:05:00-05:00');
    expect(keepsNote('a', '2026-12-10T10:00:00-05:00', {'a'}, now), isTrue, reason: 'its session is open, however old');
    expect(keepsNote('b', '2026-12-16T08:00:00-05:00', {'a'}, now), isFalse);
    expect(keepsNote('b', '2026-12-16T14:30:00+00:00', {'a'}, now), isTrue, reason: 'said 35 minutes ago, in another offset');
    expect(keepsNote('b', '', {}, now), isFalse);
  });
}
