import 'package:claudemaxxing/listen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chunks split mid-frame come out as whole frames, in order', () {
    final a = FrameAligner(4);
    expect(a.add([1, 2, 3]), isEmpty);
    expect(a.add([4, 5, 6, 7, 8, 9]), [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(a.add([10, 11, 12]), [9, 10, 11, 12]);
    expect(a.add([]), isEmpty);
  });

  test('reconnection waits 1, 2, 3 s and then 5 s at most', () {
    expect([1, 2, 3, 4, 5, 6, 40].map(retryDelay).toList(), [1, 2, 3, 4, 5, 5, 5]);
  });
}
