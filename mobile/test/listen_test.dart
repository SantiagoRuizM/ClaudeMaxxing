import 'dart:async';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/listen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends Api {
  _FakeApi() : super(Pc(name: 'PC', hosts: const [], port: 1, pin: '', token: ''));
  final sent = <String>[];

  @override
  Stream<List<int>> listen({bool aac = false}) => StreamController<List<int>>().stream;

  @override
  Future<Map<String, dynamic>> action(String section, String id, int? arg) async {
    sent.add('$section/$id');
    if (id == 'media-prev') throw ApiError(0, 'unreachable');
    return {};
  }
}

void main() {
  test('the headphones\' buttons press the PC\'s media keys while listening, and a PC that does not answer is no crash', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const channel = MethodChannel('claudemaxxing/listen');
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'metered' ? false : null);
    Future<void> press(String id) async {
      final reply = Completer<ByteData?>();
      messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('button', id)), reply.complete);
      channel.codec.decodeEnvelope((await reply.future)!); // throws if the handler failed
    }

    final api = _FakeApi();
    await PcListener.instance.start(api);
    await press('media-play');
    await press('media-next');
    await press('media-prev');
    await PcListener.instance.stop();
    await press('media-play');
    expect(api.sent, ['sound/media-play', 'sound/media-next', 'sound/media-prev']);
  });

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
