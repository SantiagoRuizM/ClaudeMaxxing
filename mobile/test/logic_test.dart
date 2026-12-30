import 'dart:convert';
import 'dart:typed_data';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/eggs.dart';
import 'package:claudemaxxing/notify.dart';
import 'package:claudemaxxing/logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final pin = 'ab' * 32;

  group('PairInfo.parse', () {
    test('reads the QR of Celular', () {
      final info = PairInfo.parse('cmx://pair?h=192.168.1.5,100.64.0.9&p=47830&f=$pin&c=0123456789abcdef&n=MY%20PC')!;
      expect(info.hosts, ['192.168.1.5', '100.64.0.9']);
      expect(info.port, 47830);
      expect(info.pin, pin);
      expect(info.code, '0123456789abcdef');
      expect(info.name, 'MY PC');
    });
    test('refuses other QRs and broken ones', () {
      expect(PairInfo.parse('https://example.com'), isNull);
      expect(PairInfo.parse('cmx://pair?h=&p=47830&f=$pin&c=x'), isNull);
      expect(PairInfo.parse('cmx://pair?h=1.2.3.4&p=99999&f=$pin&c=x'), isNull);
      expect(PairInfo.parse('cmx://pair?h=1.2.3.4&p=47830&f=short&c=x'), isNull);
      expect(PairInfo.parse('cmx://pair?h=1.2.3.4&p=47830&f=$pin'), isNull);
    });
  });

  group('sessionPlace', () {
    final now = [
      {'id': 'a', 'slot': 1},
      {'id': 'c', 'slot': 2},
    ];
    test('follows the session when others open or close', () => expect(sessionPlace('c', 2, now), 1));
    test('after a /clear, its window', () => expect(sessionPlace('b', 2, now), 1));
    test('closed', () {
      expect(sessionPlace('x', 3, now), -1);
      expect(sessionPlace('x', null, now), -1);
    });
  });

  test('mergeHosts keeps what is known of the PC, the addresses of now first', () {
    expect(mergeHosts(['192.168.1.35'], ['192.168.1.20', '100.101.102.103']), ['192.168.1.35', '100.101.102.103', '192.168.1.20']);
    expect(mergeHosts([], ['192.168.1.20']), ['192.168.1.20']);
    expect(mergeHosts(['10.0.0.9'], [for (var i = 0; i < 9; i++) '10.0.0.$i', '100.64.0.1']), allOf(hasLength(8), contains('100.64.0.1')));
  });

  group('linkPhase', () {
    LinkPhase at(int? s, {bool ever = true, bool failed = true, PhoneNet network = PhoneNet.other, bool internet = true, bool tailscaleOff = false, bool shutdown = false}) =>
        linkPhase(trouble: s == null ? null : Duration(seconds: s), everOnline: ever, failed: failed, network: network, internet: internet, tailscaleOff: tailscaleOff, shutdown: shutdown);
    test('where it is cut: the phone, Tailscale or the PC', () {
      expect(at(12, internet: false, tailscaleOff: true), LinkPhase.noNetwork);
      expect(at(5, internet: false, network: PhoneNet.cellular), LinkPhase.noNetwork);
      expect(at(12, tailscaleOff: true), LinkPhase.away);
      expect(at(12), LinkPhase.offline);
      // On the PC's Wi-Fi it answers without either.
      expect(at(null, internet: false, tailscaleOff: true), LinkPhase.online);
      expect(at(5, tailscaleOff: true), LinkPhase.reconnecting);
    });
    test('one answer lost is not shown', () => expect(at(2), LinkPhase.online));
    test('then it reconnects, and then it is lost', () {
      expect(at(4), LinkPhase.reconnecting);
      expect(at(12), LinkPhase.offline);
    });
    test('the first time it connects, until it is lost too', () {
      expect(at(5, ever: false, failed: false), LinkPhase.connecting);
      expect(at(12, ever: false), LinkPhase.offline);
      expect(at(null), LinkPhase.online);
    });
    test('without a network in the phone, it says so at once', () {
      expect(at(1, network: PhoneNet.none), LinkPhase.noNetwork);
      // The phone may have lost its default network and still reach the PC.
      expect(at(1, network: PhoneNet.none, failed: false), LinkPhase.online);
      expect(at(null, network: PhoneNet.none), LinkPhase.online);
    });
    test('on mobile data without a VPN, that is the reason, unless it answers (the PC on the phone\'s hotspot)', () {
      expect(at(5, ever: false, network: PhoneNet.cellular), LinkPhase.away);
      expect(at(30, network: PhoneNet.cellular), LinkPhase.away);
      expect(at(2, network: PhoneNet.cellular), LinkPhase.online);
      expect(at(null, network: PhoneNet.cellular), LinkPhase.online);
      expect(at(30, network: PhoneNet.cellular, shutdown: true), LinkPhase.off);
    });
    test('after a shutdown asked from here, it is off', () => expect(at(12, shutdown: true), LinkPhase.off));
  });

  test('pollDelay waits longer while it fails, less with the app on screen', () {
    expect([for (final f in [0, 1, 3, 9]) pollDelay(f, foreground: true)], [2, 1, 3, 5]);
    expect([for (final f in [0, 1, 9, 40]) pollDelay(f, foreground: false)], [3, 1, 9, 15]);
  });

  test('unseenAfter: a turn that ended waits for a look, until it works again or is on screen', () {
    Map<String, dynamic> s(String id, String state) => {'id': id, 'state': state};
    final ended = unseenAfter({}, [s('a', 'thinking'), s('b', 'speaking'), s('c', 'idle')], [s('a', 'idle'), s('b', 'idle'), s('c', 'idle')], 'b');
    expect(ended, {'a'});
    expect(unseenAfter(ended, [s('a', 'idle')], [s('a', 'idle')], null), {'a'});
    expect(unseenAfter(ended, [s('a', 'idle')], [s('a', 'thinking')], null), isEmpty);
    expect(unseenAfter(ended, [s('a', 'idle')], [], null), isEmpty);
  });

  test('outboxLeft: a message sent from here goes when the transcript has it', () {
    Map<String, dynamic> mine(String text) => {'role': 'user', 'text': text};
    final outbox = [mine('dos\nlineas'), mine('mira\n[phone attachment] foto.png'), mine('otro')];
    expect(outboxLeft(outbox, [{'role': 'assistant', 'text': 'otro'}]), outbox);
    expect(outboxLeft(outbox, [mine('dos lineas')]), outbox.sublist(1));
    expect(outboxLeft(outbox, [mine('mira\n[phone attachment] C:\\u\\20261221-100000-foto.png')]), [outbox[0], outbox[2]]);
    // The same words twice: one each.
    expect(outboxLeft([mine('si'), mine('si')], [mine('si')]), hasLength(1));
    // The same words of an hour ago are not it.
    Map<String, dynamic> at(String text, String hour) => {...mine(text), 'at': '2026-12-21T$hour:00Z'};
    expect(outboxLeft([at('sigue', '10:00')], [at('sigue', '09:00')], history: true), hasLength(1));
    expect(outboxLeft([at('sigue', '10:00')], [at('sigue', '09:58')], history: true), isEmpty);
    // A new one is, whatever the PC's clock says.
    expect(outboxLeft([at('sigue', '10:00')], [at('sigue', '09:00')]), isEmpty);
    // The PC sends a long one cut.
    final long = 'una palabra ' * 600;
    expect(outboxLeft([mine(long)], [mine('${long.substring(0, 6000)}…')]), isEmpty);
    expect(outboxLeft([mine('una palabra más')], [mine('una palabra')]), hasLength(1));
  });

  test('itemGroups: a caption starts a card, a muted text is its note', () {
    final groups = itemGroups([
      {'t': 'switch', 'id': 'a'},
      {'t': 'caption', 'text': 'PANTALLA', 'right': '2'},
      {'t': 'text', 'text': 'nota', 'tone': 'muted'},
      {'t': 'button', 'id': 'b'},
      {'t': 'text', 'text': 'otra', 'tone': 'muted'},
      {'t': 'button', 'id': 'c'},
    ]);
    expect([for (final g in groups) (g.header, g.right, g.rows.length, g.notes.length)], [('', '', 1, 0), ('PANTALLA', '2', 1, 2), ('', '', 1, 0)]);
  });

  group('mergeMessages', () {
    final one = {'role': 'user', 'text': '1'};
    final two = {'role': 'assistant', 'text': '2'};
    test('appends new lines', () {
      expect(mergeMessages([one], {'reset': false, 'items': [two]}), [one, two]);
    });
    test('replaces everything after a reset', () {
      expect(mergeMessages([one], {'reset': true, 'items': [two]}), [two]);
    });
    test('keeps the last ones only', () {
      final many = List.generate(5, (i) => {'text': '$i'});
      expect(mergeMessages(many, {'items': <Map<String, dynamic>>[]}, max: 3).map((m) => m['text']), ['2', '3', '4']);
    });
  });

  test('choiceStep: relative steps, or the place in the list', () {
    expect(choiceStep(['1', '2', '4'], '2', '4'), 1);
    expect(choiceStep(['1', '2', '4'], '4', '1'), -2);
    expect(choiceStep(['', 'C:/a', 'C:/b'], '', 'C:/b', absolute: true), 2);
  });

  test('egg frames decode and cycle for each active state', () {
    final frames = EggFrames.fromJson({
      'interval': 120,
      'still': base64Encode([0]),
      'thinking': List.generate(9, (i) => base64Encode([i + 1])),
      'speaking': List.generate(8, (i) => base64Encode([i + 11])),
    });
    expect(frames.interval, const Duration(milliseconds: 120));
    expect(frames.bytesAt('idle', 241), Uint8List.fromList([0]));
    expect(frames.bytesAt('thinking', 8), [9]);
    expect(frames.bytesAt('thinking', 9), [1]);
    expect(frames.bytesAt('speaking', 7), [18]);
    expect(frames.bytesAt('speaking', 8), [11]);
    expect(frames.imageAt('speaking', 8).bytes, same(frames.bytesAt('speaking', 8)));
  });

  test('a symbol change is announced once, per PC, and picks its status bar icon', () {
    var changes = 0;
    void count() => changes++;
    EggCache.changes.addListener(count);
    EggCache.use('pin', 'egg');
    EggCache.use('pin', 'egg');
    EggCache.use('pin', 'flame');
    EggCache.changes.removeListener(count);
    expect(changes, 2);
    expect(EggCache.symbolOf('pin'), 'flame');
    expect(EggCache.symbolOf('other'), isNull);
    expect(statusIcon('egg'), 'ic_stat_egg');
    expect(statusIcon('not_in_this_apk'), 'ic_launcher_monochrome');
    expect(statusIcon(null), 'ic_launcher_monochrome');
  });

  test('attachment lines show only file names and preserve the remaining text', () {
    final parts = splitAttachments([
      'Caption',
      '',
      r'[phone attachment] C:\uploads\20261120-204500-foto.jpg',
      r'[phone attachment transcript] C:\uploads\20261120-204500-nota.m4a.txt (what it says)',
      '[phone attachment] /uploads/meeting notes.pdf',
      'Mention [phone attachment] in text',
      '[phone attachment]',
    ].join('\r\n'));
    expect(parts.textLines, ['Caption', '', 'Mention [phone attachment] in text', '[phone attachment]']);
    expect(parts.attachments, ['foto.jpg', 'meeting notes.pdf']);
    expect(splitAttachments('Plain message').attachments, isEmpty);
  });

  test('pickDictationLocale: the phone language, not the recognizer default', () {
    expect(pickDictationLocale(['en_US', 'es_ES', 'es_CO'], 'es-CO', 'en_US'), 'es_CO');
    expect(pickDictationLocale(['en_US', 'es_ES'], 'es-CO', 'en_US'), 'es_ES');
    expect(pickDictationLocale(['en_US'], 'es-CO', 'en_US'), 'es-CO');
    expect(pickDictationLocale([], 'es-CO', null), 'es-CO');
    expect(pickDictationLocale([], 'und', 'en_US'), 'en_US');
  });

  test('matchCommands: a bare /word, starts-with first, none after a space', () {
    final all = [for (final n in ['/clear', '/ship', '/maxx-pdf:pdf-markdown', '/plan']) <String, dynamic>{'name': n}];
    names(String text) => matchCommands(all, text).map((c) => c['name']).toList();
    expect(names('/'), ['/clear', '/ship', '/maxx-pdf:pdf-markdown', '/plan']);
    expect(names('/pdf'), ['/maxx-pdf:pdf-markdown']);
    expect(names('/P'), ['/plan', '/ship', '/maxx-pdf:pdf-markdown']);
    expect(names('/goal '), isEmpty);
    expect(names('hola /goal'), isEmpty);
  });

  test('a saved PC round-trips', () {
    final pc = Pc(name: 'PC', hosts: ['10.0.0.2'], port: 47830, pin: pin, token: 't' * 64, lastHost: '10.0.0.2');
    final back = Pc.fromJson(pc.toJson());
    expect([back.name, back.hosts, back.port, back.pin, back.token, back.lastHost], [pc.name, pc.hosts, pc.port, pc.pin, pc.token, pc.lastHost]);
  });

  test('withVoices puts each voice note before the first message said after it', () {
    final items = [
      {'role': 'user', 'text': 'hola', 'at': '2026-11-21T14:00:00Z'},
      {'role': 'assistant', 'text': 'listo', 'at': '2026-11-21T14:01:00Z'},
      {'role': 'user', 'text': 'sigue', 'at': '2026-11-21T14:05:00Z'},
    ];
    final voices = [
      {'role': 'voice', 'at': '2026-11-21T09:06:00-05:00'}, // 14:06 UTC: after everything
      {'role': 'voice', 'at': '2026-11-21T09:01:30-05:00'}, // 14:01:30 UTC: between listo and sigue
    ];
    final merged = withVoices(items, voices);
    expect(merged.map((m) => m['text'] ?? m['at']).toList(),
        ['hola', 'listo', '2026-11-21T09:01:30-05:00', 'sigue', '2026-11-21T09:06:00-05:00']);
    expect(withVoices(items, []), same(items));
  });
  test('statusParts: place with the worktree only when there is one, and the model with the context', () {
    final p = statusParts({'model': 'Opus 5.5', 'effort': 'high', 'folder': 'ClaudeMaxxing', 'branch': 'feat/ambientes',
      'worktree': '', 'env': 'StartDay', 'context': 34, 'cache': '◷ 115k → 17:18', 'cost': 1.842, 'elapsed': '1h12m'})!;
    expect(p, (place: 'ClaudeMaxxing · feat/ambientes', model: 'Opus 5.5 high · 34%'));
    final w = statusParts({'folder': 'ClaudeMaxxing', 'branch': 'fix/x', 'worktree': 'whip-umbral', 'context': null, 'cost': null})!;
    expect(w.place, 'ClaudeMaxxing · fix/x (whip-umbral)');
    expect(w.model, '');
    expect(statusParts(null), isNull);
  });
  test('apkUpdate: only a newer X.Y.Z that has the APK', () {
    Map release(String tag, [String asset = 'ClaudeMaxxing.apk']) => {'tag_name': tag, 'assets': [{'name': asset}]};
    expect(apkUpdate(release('v1.10.0'), '1.9.9'), '1.10.0');
    expect(apkUpdate(release('v1.2.0'), '1.2.0'), isNull);
    expect(apkUpdate(release('v1.1.9'), '1.2.0'), isNull);
    expect(apkUpdate(release('v2.0.0-beta'), '1.2.0'), isNull);
    expect(apkUpdate(release('v2.0.0', 'ClaudeMaxxing-2.0.0.zip'), '1.2.0'), isNull);
    expect(apkUpdate({'message': 'Not Found'}, '1.2.0'), isNull);
  });

  test('a PC file opens in the app or in the phone apps by its type', () {
    expect(fileView('image/jpeg'), FileView.image);
    expect(fileView('image/svg+xml'), FileView.external);
    expect(fileView('text/markdown'), FileView.text);
    expect(fileView('text/html'), FileView.external);
    expect(fileView('application/pdf'), FileView.external);
  });

  test('a PC file gets a name the phone can save', () {
    expect(safeFileName('informe.pdf', 'application/pdf'), 'informe.pdf');
    expect(safeFileName('Chrome | inicio: hoy', 'image/jpeg'), 'Chrome _ inicio_ hoy.jpg');
    expect(safeFileName('foto.JPEG', 'image/jpeg'), 'foto.JPEG');
    expect(safeFileName('../..', 'text/plain'), 'file.._...txt');
    expect(safeFileName('a' * 100, 'application/pdf').length, 84);
  });
}
