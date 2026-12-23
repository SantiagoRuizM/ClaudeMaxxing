// A PC with made-up sessions for the widget tests: an HttpClient in memory that answers as lib\mobile.ps1 does, so the
// app runs whole, its states included (no network, a PC that stops answering, one that comes back).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:claudemaxxing/api.dart';
import 'package:claudemaxxing/link.dart' show Json;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePc extends HttpOverrides {
  /// Answers while true; else every connection fails, as with the PC asleep.
  bool up = true;

  /// The sound and the sections as an older ClaudeMaxxing describes them (no sound in /state).
  bool old = false;
  /// The path whose requests get there but whose answers are lost.
  String? cut;
  /// The addresses it says it has now; a PC from before /hosts, without them.
  List<String> hosts = [];
  final requests = <String>[];
  final actions = <Json>[];
  /// The icons by color (/eggs), a dot for the ones not here.
  Json eggs = {};
  bool muted = false;
  bool playing = true;
  bool dark = false;
  int? shutdown;
  /// What /messages adds from the offset the app has on: [messages] first, then these.
  final later = <Json>[];

  static const _dot = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

  static Pc get pc => Pc(name: 'ESTUDIO', hosts: ['192.168.1.20'], port: 47830, pin: 'ab' * 32, token: 't' * 64, lastHost: '192.168.1.20');

  List<Json> sessions = [
    _session(1, 'Emilio', 'asistente', '#D97757', 'tienda-web', 'thinking', branch: 'feat/checkout', context: 34, cost: 1.84),
    _session(2, 'Renata', 'revisora', '#6A9BCC', 'api-pagos', 'idle', branch: 'main', context: 61, cost: 0.92),
    _session(3, 'Julián', '', '#788C5D', 'notas', 'speaking', branch: 'main', context: 12, cost: 0.10),
  ];

  static Json _session(int n, String name, String role, String color, String folder, String state, {String branch = '', int context = 0, double cost = 0}) => {
        'id': '0000000$n-0000-4000-8000-000000000000', 'slot': n, 'name': name, 'role': role, 'color': color, 'dir': 'C:\\proyectos\\$folder',
        'folder': folder, 'state': state, 'canWrite': true,
        'status': {'model': 'Opus 5.5', 'effort': 'high', 'folder': folder, 'branch': branch, 'worktree': '', 'env': '', 'context': context, 'cost': cost, 'elapsed': '1h12m', 'cache': ''},
      };

  Json get state => {
        'pc': 'ESTUDIO', 'language': 'es', 'symbol': 'egg',
        'account': {'title': 'Plan Max', 'detail': 'ana@example.com'},
        'plan': {
          'session': {'percent': 42, 'active': true, 'reset': 'Se renueva en 2 h 13 min'},
          'weekly': {'percent': 68, 'active': true, 'reset': 'Se renueva en 3 d 4 h'},
        },
        'sections': [
          for (final (id, label) in const [
            ('power', 'Energía'), ('sound', 'Sonido'), ('screen', 'Pantalla'), ('home', 'Inicio'), ('plan', 'Planear sesión'), ('usage', 'Uso y agenda'),
            ('stats', 'Estadísticas'), ('envs', 'Ambientes'), ('music', 'Música'), ('code', 'Claude Code'), ('whip', 'Maxx Whip'), ('skills', 'Skills y MCP'),
            ('anthropic', 'Extras de Anthropic'), ('voice', 'Voz'), ('pcs', 'Otros PCs'), ('whisper', 'Maxx Whisper'), ('mobile', 'Celular'), ('settings', 'Configuración'),
          ])
            if (old || !const ['home', 'plan', 'anthropic'].contains(id)) {'id': id, 'label': label},
        ],
        'sessions': sessions,
        'newSession': {
          't': 'choice', 'id': 'new-session', 'label': 'Nueva sesión', 'current': '', 'enabled': true, 'absolute': true,
          'options': [
            {'k': '', 'label': 'Elige una carpeta'}, {'k': r'C:\proyectos\tienda-web', 'label': 'tienda-web'},
            {'k': r'C:\proyectos\api-pagos', 'label': 'api-pagos'}, {'k': r'C:\proyectos\notas', 'label': 'notas'},
          ],
        },
        'endItems': [
          {'t': 'button', 'id': 'close-all', 'label': 'Cerrar todas las sesiones (3)', 'accent': false, 'pc': false, 'danger': true, 'confirm': '¿Cerrar todas?'},
          {'t': 'button', 'id': 'account-switch', 'label': 'Cerrar sesión de Claude', 'accent': false, 'pc': true, 'danger': true, 'confirm': '¿Cerrar la cuenta?'},
        ],
        if (!old) 'sound': {'muted': muted, 'title': 'Weightless', 'artist': 'Marconi Union', 'app': 'Spotify', 'playing': playing},
        if (!old) 'power': {'dark': dark, 'shutdown': shutdown},
      };

  Json section(String id) => {
        'id': id, 'title': id,
        'items': switch (id) {
          'sound' => [
              {'t': 'caption', 'text': 'ALTAVOCES DEL PC'},
              {'t': 'switch', 'id': 'pc-mute', 'label': 'Silenciar el PC', 'sub': 'Callan los altavoces del PC, también las voces de las sesiones. Con el altavoz de arriba en la app lo sigues oyendo aquí.', 'on': muted, 'enabled': true},
              {'t': 'caption', 'text': 'CANCIONES'},
              {'t': 'row', 'label': 'Weightless', 'sub': 'Marconi Union · Spotify', 'right': 'Sonando', 'color': '', 'tone': 'ok'},
              {'t': 'text', 'text': 'Como las teclas multimedia del teclado: obedece la app que tenga la música en el PC (el navegador, Spotify...).', 'tone': 'muted'},
              {'t': 'button', 'id': 'media-play', 'label': 'Pausar o seguir', 'accent': true},
              {'t': 'button', 'id': 'media-next', 'label': 'Siguiente'},
              {'t': 'button', 'id': 'media-prev', 'label': 'Anterior'},
            ],
          'power' => [
              {'t': 'caption', 'text': 'PANTALLA'},
              {'t': 'text', 'text': 'Negro en todas las pantallas y el brillo al mínimo; las sesiones, la red y los servidores siguen. En el PC, Esc la quita.', 'tone': 'muted'},
              {'t': 'button', 'id': 'dark-on', 'label': 'Oscurecer la pantalla', 'pc': true},
              {'t': 'caption', 'text': 'APAGAR'},
              {'t': 'text', 'text': 'Cierra todo, también las sesiones de Claude Code, y apaga el PC un minuto después: hasta entonces puedes cancelarlo.', 'tone': 'muted'},
              {'t': 'button', 'id': 'shutdown', 'label': 'Apagar el PC', 'pc': true, 'confirm': '¿Apagar ESTUDIO? Se cierra todo lo abierto, también las sesiones de Claude Code.'},
            ],
          'anthropic' => <Json>[],
          _ => [
              {'t': 'caption', 'text': 'AJUSTES DE LAS SESIONES'},
              {'t': 'choice', 'id': 'code-per', 'label': 'Por pantalla', 'current': '2', 'enabled': true, 'options': [{'k': '1', 'label': '1 sesión'}, {'k': '2', 'label': '2 sesiones'}, {'k': '4', 'label': '4 sesiones'}]},
              {'t': 'switch', 'id': 'code-limit', 'label': 'Una sesión por hueco, hasta 4', 'sub': '', 'on': true, 'enabled': true},
              {'t': 'switch', 'id': 'code-worktree', 'label': 'Un worktree por sesión en el mismo repo', 'sub': 'Cada sesión trabaja en su copia', 'on': false, 'enabled': true},
              {'t': 'stepper', 'id': 'whip-threshold', 'label': 'Se activa', 'value': '80%'},
              {'t': 'row', 'label': 'Emilio · asistente', 'sub': 'tienda-web', 'right': '', 'color': '#D97757', 'tone': ''},
              {'t': 'button', 'id': 'open-pc', 'label': 'Abrir en el PC', 'pc': true},
            ],
        },
      };

  List<Json> messages = [
    {'role': 'user', 'text': 'Haz que el pago falle con un mensaje claro si la tarjeta está vencida', 'at': '2026-12-20T15:02:00Z'},
    {'role': 'assistant', 'text': 'Lo reviso. El error llega como `card_expired`, pero la pantalla solo dice **"Error"**.', 'at': '2026-12-20T15:02:20Z'},
    {'role': 'tool', 'text': 'Read: src/checkout/errors.ts', 'at': '2026-12-20T15:02:24Z'},
    {'role': 'tool', 'text': 'Edit: src/checkout/errors.ts', 'at': '2026-12-20T15:02:40Z'},
    {'role': 'tool', 'text': 'Bash: npm test -- checkout', 'at': '2026-12-20T15:03:00Z'},
    {'role': 'assistant', 'text': 'Listo. Ahora dice **"Tu tarjeta está vencida: usa otra"** y ofrece cambiarla.\n\n- 14 tests en verde\n- Sin cambios en la API\n\n```\ncheckout/errors.ts | 12 ++++++--\n```', 'at': '2026-12-20T15:03:30Z'},
    {'role': 'user', 'text': 'Perfecto, ¿y si no tiene fondos?', 'at': '2026-12-20T15:04:00Z'},
  ];

  (int, Object) answer(String method, Uri uri, Json body) {
    requests.add('$method ${uri.path}');
    final q = uri.queryParameters;
    switch ('$method ${uri.path}') {
      case 'GET /info': return (200, {'app': 'ClaudeMaxxing', 'pc': 'ESTUDIO'});
      case 'GET /state': return (200, state);
      case 'GET /hosts': return hosts.isEmpty ? (404, {'error': 'unknown route'}) : (200, {'hosts': hosts});
      case 'GET /section': return (200, section('${q['id']}'));
      case 'GET /eggs': return (200, eggs[q['color']] ?? {'interval': 120, 'still': _dot, 'thinking': [_dot], 'speaking': [_dot]});
      case 'GET /voices': return (200, {'voices': <Json>[]});
      case 'GET /messages':
        final after = int.parse(q['after']!);
        return (200, {'offset': later.length, 'reset': after < 0, 'items': after < 0 ? [...messages, ...later] : later.sublist(after)});
      case 'POST /action':
        actions.add(body);
        if (body['id'] == 'pc-mute') muted = body['arg'] == null ? !muted : body['arg'] == 1;
        if (body['id'] == 'media-play') playing = !playing;
        if ('${body['id']}'.startsWith('dark-')) dark = body['id'] == 'dark-on';
        if (body['id'] == 'shutdown') shutdown = 60;
        if (body['id'] == 'shutdown-cancel') shutdown = null;
        return (200, {'ok': true, 'message': '', 'section': section('${body['section']}')});
    }
    return (200, {'ok': true});
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(this);

  /// The channels the app calls at start, silent: storage ([stored]), folders, sounds, the PC's speaker and the call.
  static void mockChannels(Directory dir, Map<String, String> stored) {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void on(String name, Future<Object?> Function(MethodCall) f) => m.setMockMethodCallHandler(MethodChannel(name), f);
    on('plugins.it_nomads.com/flutter_secure_storage', (c) async {
      final key = '${(c.arguments as Map?)?['key']}';
      if (c.method == 'write') stored[key] = '${(c.arguments as Map)['value']}';
      if (c.method == 'read') return stored[key];
      return null;
    });
    on('plugins.flutter.io/path_provider', (c) async => dir.path);
    for (final name in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'claudemaxxing/voice', 'claudemaxxing/call', 'claudemaxxing/update']) {
      on(name, (c) async => null);
    }
    on('claudemaxxing/net', (c) async => c.method == 'watch' ? {'net': 'other', 'internet': true, 'tailscale': false} : null);
    // Every audio player opens a channel of its own; a real one that says nothing.
    m.allMessagesHandler = (channel, handler, message) async =>
        channel.startsWith('xyz.luan/audioplayers') ? const StandardMethodCodec().encodeSuccessEnvelope(null) : handler?.call(message);
    on('claudemaxxing/listen', (c) async => c.method == 'metered' ? false : null);
  }
}

class _Client implements HttpClient {
  _Client(this.pc);
  final FakePc pc;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (!pc.up) throw const SocketException('No route to host');
    return _Request(pc, method, url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Request implements HttpClientRequest {
  _Request(this.pc, this.method, this.uri);
  final FakePc pc;
  @override
  final String method;
  @override
  final Uri uri;
  final _body = BytesBuilder();
  @override
  final HttpHeaders headers = _Headers();
  @override
  int contentLength = 0;
  @override
  void add(List<int> data) => _body.add(data);
  @override
  Future<HttpClientResponse> close() async {
    if (!pc.up) throw const SocketException('Connection reset');
    if (uri.path == '/listen') return _Response(200, StreamController<List<int>>().stream);
    final text = utf8.decode(_body.takeBytes(), allowMalformed: true);
    final (status, data) = pc.answer(method, uri, text.startsWith('{') ? jsonDecode(text) as Json : {});
    if (uri.path == pc.cut) throw const SocketException('Connection reset');
    return _Response(status, Stream.value(Uint8List.fromList(utf8.encode(jsonEncode(data)))));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response extends StreamView<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, super.stream);
  @override
  final int statusCode;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
