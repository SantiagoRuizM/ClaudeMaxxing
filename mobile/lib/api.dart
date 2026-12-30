// Talks to the ClaudeMaxxing tray on a PC (lib\mobile.ps1): HTTPS to the addresses the QR listed, accepting only
// the certificate whose SHA-256 the QR carried, with the token pairing gave this phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A paired PC, as saved on the phone.
class Pc {
  Pc({required this.name, required this.hosts, required this.port, required this.pin, required this.token, this.lastHost});

  final String name;
  List<String> hosts; // the QR's, and the ones the PC says it has since
  final int port;
  final String pin;
  final String token;
  String? lastHost;

  Map<String, dynamic> toJson() => {'name': name, 'hosts': hosts, 'port': port, 'pin': pin, 'token': token, 'lastHost': lastHost};

  factory Pc.fromJson(Map<String, dynamic> j) => Pc(
        name: j['name'] as String,
        hosts: (j['hosts'] as List).cast<String>(),
        port: j['port'] as int,
        pin: j['pin'] as String,
        token: j['token'] as String,
        lastHost: j['lastHost'] as String?,
      );
}

/// What the QR in Celular holds: cmx://pair?h=<hosts>&p=<port>&f=<sha256>&c=<code>&n=<PC name>.
class PairInfo {
  PairInfo(this.hosts, this.port, this.pin, this.code, this.name);

  final List<String> hosts;
  final int port;
  final String pin;
  final String code;
  final String name;

  static PairInfo? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme != 'cmx' || uri.host != 'pair') return null;
    final q = uri.queryParameters;
    final hosts = (q['h'] ?? '').split(',').where((h) => h.isNotEmpty).toList();
    final port = int.tryParse(q['p'] ?? '');
    final pin = (q['f'] ?? '').toLowerCase();
    final code = q['c'] ?? '';
    if (hosts.isEmpty || port == null || port < 1 || port > 65535) return null;
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(pin) || code.isEmpty) return null;
    return PairInfo(hosts, port, pin, code, q['n'] ?? 'PC');
  }
}

class ApiError implements Exception {
  ApiError(this.status, this.message, {this.sent = false});
  final int status; // 0: the PC could not be reached
  final String message;
  final bool sent; // the PC may have it: no answer came, or it was cut (the phone changed networks)
  @override
  String toString() => message;
}

String fingerprint(List<int> der) => sha256.convert(der).toString();

HttpClient _client(String pin) {
  // No trusted roots: Dart asks the callback only about certificates it does not trust, so it must trust none.
  final c = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = const Duration(seconds: 4)
    // The app asks every 2 seconds, so it keeps its connection; less than the PC's 45 s (lib\mobile.cs IdleTimeoutMs).
    ..idleTimeout = const Duration(seconds: 30)
    ..maxConnectionsPerHost = 4;
  c.badCertificateCallback = (cert, host, port) => fingerprint(cert.der) == pin;
  return c;
}

/// One request to one address: the decoded JSON (with [binary], the body's bytes), or an ApiError. Through [kept], the
/// connection stays open for the next one; an older PC closes it, and the next one opens another.
Future<dynamic> _send(String pin, String host, int port, String method, String path,
    {Map<String, String>? query, Object? body, List<int>? rawBody, String? token, bool binary = false, HttpClient? kept,
    Duration answerWithin = const Duration(seconds: 30)}) async {
  final client = kept ?? _client(pin);
  HttpClientRequest? req;
  var sent = false;
  try {
    final uri = Uri(scheme: 'https', host: host, port: port, path: path, queryParameters: query);
    req = await client.openUrl(method, uri).timeout(const Duration(seconds: 6));
    if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    if (rawBody != null || body != null) {
      final bytes = rawBody ?? utf8.encode(jsonEncode(body));
      req.headers.contentType = rawBody == null ? ContentType.json : ContentType.binary;
      req.contentLength = bytes.length;
      req.add(bytes);
      // A file cut halfway never got there: the PC takes only whole ones.
      if (rawBody != null) await req.flush().timeout(const Duration(minutes: 2));
    }
    sent = true;
    final res = await req.close().timeout(answerWithin);
    final bytes = (await res.fold<BytesBuilder>(BytesBuilder(copy: false), (b, chunk) => b..add(chunk))).takeBytes();
    if (binary && res.statusCode == 200) return bytes;
    final text = utf8.decode(bytes);
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode != 200) {
      final msg = data is Map && data['error'] != null ? '${data['error']}' : 'HTTP ${res.statusCode}';
      throw ApiError(res.statusCode, msg);
    }
    return data;
  } on ApiError {
    rethrow;
  } on Object catch (e) {
    req?.abort(); // its connection only: the client's others may be sending a message
    throw ApiError(0, e.toString(), sent: sent);
  } finally {
    if (kept == null) client.close(force: true);
  }
}

/// The first of the PC's addresses that answers /info with the pinned certificate, asking all at once: a PC on
/// several networks (home Wi-Fi, its own hotspot, Tailscale) lists addresses this phone can't reach.
Future<String?> reachable(String pin, List<String> hosts, int port) {
  final found = Completer<String?>();
  var pending = hosts.length;
  if (pending == 0) return Future.value(null);
  for (final host in hosts) {
    _send(pin, host, port, 'GET', '/info').then((_) {
      if (!found.isCompleted) found.complete(host);
    }, onError: (_) {
      if (--pending == 0 && !found.isCompleted) found.complete(null);
    });
  }
  return found.future;
}

/// Pairs with the PC in the QR, through the first address that answers. Returns the PC to save.
Future<Pc> pair(PairInfo info, String deviceName) async {
  final host = await reachable(info.pin, info.hosts, info.port);
  if (host == null) throw ApiError(0, info.hosts.join(', '));
  final data = await _send(info.pin, host, info.port, 'POST', '/pair', body: {'code': info.code, 'device': deviceName});
  return Pc(name: info.name, hosts: info.hosts, port: info.port, pin: info.pin, token: data['token'] as String, lastHost: host);
}

class Api {
  Api(this.pc);
  final Pc pc;
  HttpClient? _kept;

  /// Lets go of the kept connections: the phone changed networks, and they may hang instead of failing. Without [force],
  /// what is on its way through them goes on.
  void disconnect({bool force = true}) {
    _kept?.close(force: force);
    _kept = null;
  }

  /// Through the address that answered last; when it stops answering (another network), the others are asked
  /// all at once and the first to answer is used from then on. [repeatable]: the PC takes it once however often it gets it.
  Future<dynamic> call(String method, String path,
      {Map<String, String>? query, Object? body, List<int>? rawBody, bool binary = false, bool repeatable = false, Duration answerWithin = const Duration(seconds: 30)}) async {
    final last = pc.lastHost;
    final kept = _kept ??= _client(pc.pin);
    // An upload is sent once, after confirming a reachable address.
    if (last != null && (rawBody == null || repeatable)) {
      try {
        return await _send(pc.pin, last, pc.port, method, path,
            query: query, body: body, rawBody: rawBody, token: pc.token, binary: binary, kept: kept, answerWithin: answerWithin);
      } on ApiError catch (e) {
        // Something the PC may have done already is not asked for twice.
        if (e.status != 0 || (e.sent && method != 'GET' && !repeatable)) rethrow;
        if (identical(_kept, kept)) disconnect(force: false);
      }
    }
    final host = await reachable(pc.pin, pc.hosts, pc.port);
    if (host == null) throw ApiError(0, pc.hosts.join(', '));
    pc.lastHost = host;
    return _send(pc.pin, host, pc.port, method, path,
        query: query, body: body, rawBody: rawBody, token: pc.token, binary: binary, kept: _kept ??= _client(pc.pin), answerWithin: answerWithin);
  }

  /// The addresses the PC has now.
  Future<List<String>> hosts() async => ((await call('GET', '/hosts')) as Map<String, dynamic>)['hosts'].cast<String>().toList() as List<String>;

  /// With refresh (pull to refresh) the PC also asks Anthropic for the plan now.
  Future<Map<String, dynamic>> state({bool refresh = false}) async =>
      (await call('GET', '/state', query: refresh ? {'refresh': '1'} : null, answerWithin: const Duration(seconds: 8))) as Map<String, dynamic>;
  Future<void> close(String session) => call('POST', '/close', body: {'session': session});
  Future<Map<String, dynamic>> section(String id) async => (await call('GET', '/section', query: {'id': id})) as Map<String, dynamic>;
  Future<Map<String, dynamic>> action(String section, String id, int? arg) async =>
      (await call('POST', '/action', body: {'section': section, 'id': id, 'arg': arg})) as Map<String, dynamic>;
  Future<Map<String, dynamic>> messages(String session, int after) async =>
      (await call('GET', '/messages', query: {'session': session, 'after': '$after'})) as Map<String, dynamic>;
  Future<void> prompt(String session, String text) => call('POST', '/prompt', body: {'session': session, 'text': text});
  Future<void> stop(String session) => call('POST', '/stop', body: {'session': session});
  Future<List<Map<String, dynamic>>> commands() async =>
      ((await call('GET', '/commands') as Map<String, dynamic>)['commands'] as List? ?? []).cast<Map<String, dynamic>>();
  Future<Map<String, dynamic>> eggs(String color, [String? symbol]) async =>
      (await call('GET', '/eggs', query: {'color': color, if (symbol != null) 'symbol': symbol})) as Map<String, dynamic>;
  Future<void> upload(String session, String name, List<int> bytes, String caption) =>
      call('POST', '/upload', query: {'session': session, 'name': name, 'caption': caption}, rawBody: bytes);
  /// The PC's music paused (false) or on again; true when that changed something.
  Future<bool> music(bool on) async => (await call('POST', '/music', body: {'on': on}) as Map)['changed'] == true;
  /// Something dictated, for the PC to send where it goes; [dictation] says how it is going.
  Future<String> dictate(String text) async => '${(await call('POST', '/dictate', body: {'text': text}) as Map)['id']}';
  Future<Map<String, dynamic>> dictation(String id) async => (await call('GET', '/dictate', query: {'id': id})) as Map<String, dynamic>;
  Future<void> dictateTrace(String text) => call('POST', '/dictate-trace', body: {'text': text});
  Future<void> confirmDictation(String id) => call('POST', '/dictate-confirm', body: {'id': id});
  /// The languages the PC writes the phone's microphone in, and a piece of it: ears.dart.
  Future<List<String>> hearing() async => ((await call('GET', '/hear') as Map)['languages'] as List).cast<String>();
  Future<Map<String, dynamic>> hear(String id, int number, String language, List<int> pcm, {bool last = false}) async =>
      (await call('POST', '/hear', query: {'id': id, 'n': '$number', 'lang': language, if (last) 'end': '1'},
          rawBody: pcm, repeatable: true, answerWithin: const Duration(seconds: 6))) as Map<String, dynamic>;
  Future<void> unpair() => call('POST', '/unpair');
  Future<Map<String, dynamic>> voices(String after) async =>
      (await call('GET', '/voices', query: {'after': after})) as Map<String, dynamic>;
  /// A file the PC offers (a chat attachment, a window of Pantalla), by the id it gave.
  Future<Uint8List> file(String id) async => (await call('GET', '/file', query: {'id': id}, binary: true)) as Uint8List;
  Future<Map<String, dynamic>> voice(String id) async => (await call('GET', '/voice', query: {'id': id})) as Map<String, dynamic>;

  /// What the PC's speakers play, live: 16-bit PCM, 48 kHz stereo, or with [aac] AAC in ADTS frames at 128 kbit/s,
  /// until the PC stops or the listener cancels.
  Stream<List<int>> listen({bool aac = false}) async* {
    final host = pc.lastHost ?? await reachable(pc.pin, pc.hosts, pc.port);
    if (host == null) throw ApiError(0, pc.hosts.join(', '));
    pc.lastHost = host;
    final client = _client(pc.pin);
    try {
      final uri = Uri(scheme: 'https', host: host, port: pc.port, path: '/listen', queryParameters: aac ? {'codec': 'aac'} : null);
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${pc.token}');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) throw ApiError(res.statusCode, 'HTTP ${res.statusCode}');
      // The PC sends a frame a second even in silence: a longer gap is a dead connection.
      yield* res.timeout(const Duration(seconds: 5));
    } finally {
      client.close(force: true);
    }
  }
}
