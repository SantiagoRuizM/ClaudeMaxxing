// The link with the PC on screen: asks for its state while the app lives, keeps the last one (on disk too, so the app
// opens with something to show) and says how the connection is. The screens listen to it; nothing else asks for /state.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'eggs.dart';
import 'logic.dart';
import 'strings.dart';

typedef Json = Map<String, dynamic>;

class PcLink extends ChangeNotifier {
  PcLink(this.pc) : api = Api(pc);

  final Pc pc;
  final Api api;

  /// The PC no longer knows this phone.
  VoidCallback? onRevoked;

  /// A new state of the PC, with the one before (null, the first): what rings and what the notification shows.
  void Function(Json? before, Json now)? onState;

  /// The PC has other addresses than the ones saved: [pc] has them, to be saved.
  VoidCallback? onHosts;

  /// Every answer, changed or not: what is downloaded along (the voice notes).
  VoidCallback? onAnswer;

  Json? state;

  /// The last items of each section, so it opens drawn while the PC answers with the ones of now.
  final sections = <String, List<Json>>{};
  LinkPhase phase = LinkPhase.connecting;

  /// The phone's side, which says where the connection is cut.
  PhoneSide phone = _unsaid;

  /// Tailscale is being turned on from here, and that the last try did not.
  bool turning = false, tailscaleFailed = false;

  /// The connection just came back: said for a moment.
  bool back = false;

  /// When the PC last answered (also before the app was closed).
  DateTime? lastSeen;
  Set<String> unseen = {};
  bool foreground = true;

  /// The sessions the last answer lacked: closed when the next one lacks them too, as the PC lists none if it can't read
  /// its file once.
  Set<String> _missing = {};

  /// [state] is the one kept on disk, from before the app was closed.
  bool _fromDisk = false;

  /// The PCs forgotten: what the phone kept of them is not written again.
  static final _forgotten = <String>{};

  static const _net = MethodChannel('claudemaxxing/net');
  static const PhoneSide _unsaid = (net: PhoneNet.other, internet: true, tailscale: true);
  final _chats = <String, Chat>{};
  AppLifecycleListener? _life;
  Timer? _next, _watch, _backOver;
  Future<void>? _running;
  DateTime? _troubleSince;
  DateTime _savedAt = DateTime(0), _hostsAt = DateTime(0);
  String _text = '';
  String? _watching;
  int _failures = 0;
  int _edits = 0; // bumped by act: a state asked for before it is old
  bool _failed = false, _everOnline = false, _again = false, _disposed = false, _shutdown = false;

  /// The PC answers: its controls work. Without it they are shown, but off.
  bool get live => phase == LinkPhase.online;

  /// Given up on for now: what is shown is from before.
  bool get lost => phase != LinkPhase.connecting && phase != LinkPhase.online && phase != LinkPhase.reconnecting;

  /// The phone can reach this PC through Tailscale, once it is on.
  bool get usesTailscale => pc.hosts.any(isTailscale);
  List<Json> get sessions => (state?['sessions'] as List? ?? const []).cast<Json>();
  Json? get sound => state?['sound'] as Json?;

  void start() {
    _forgotten.remove(pc.pin);
    _life = AppLifecycleListener(onStateChange: (s) {
      final now = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
      if (now == foreground) return;
      foreground = now;
      if (now) {
        _look();
        // A request Android froze in the background is no lost connection.
        if (live) _troubleSince = null;
        poll();
      } else {
        unawaited(_save());
      }
    });
    _net.setMethodCallHandler((call) async {
      if (call.method == 'network') _networkIs(_phoneOf(call.arguments));
    });
    unawaited(_askPhone());
    unawaited(_load());
    poll();
  }

  @override
  void dispose() {
    unawaited(_save());
    _disposed = true;
    _life?.dispose();
    _next?.cancel();
    _watch?.cancel();
    _backOver?.cancel();
    api.disconnect();
    for (final chat in _chats.values) {
      chat.dispose();
    }
    super.dispose();
  }

  static PhoneSide _phoneOf(Object? said) => said is! Map
      ? _unsaid
      : (net: PhoneNet.values.asNameMap()[said['net']] ?? PhoneNet.other, internet: said['internet'] != false, tailscale: said['tailscale'] != false);

  /// The card says it even when the phase stays the same.
  void _phoneIs(PhoneSide side) {
    if (_disposed || side == phone) return;
    phone = side;
    notifyListeners();
  }

  Future<void> _askPhone() async {
    try {
      _phoneIs(_phoneOf(await _net.invokeMethod<Object>('watch')));
    } on Object {
      // Not on Android: nothing is blamed on the phone.
    }
  }

  /// Turns Tailscale on without leaving the app, and looks for the PC through it.
  Future<void> turnOnTailscale() async {
    if (turning) return;
    turning = true;
    tailscaleFailed = false;
    notifyListeners();
    try {
      final asked = await _net.invokeMethod<bool>('tailscaleOn') ?? false;
      for (var i = 0; asked && i < 20 && !phone.tailscale && !_disposed; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        await _askPhone();
      }
    } on PlatformException {
      // Said below: it is not on.
    }
    // Tailscale takes a moment to find the PC.
    for (var i = 0; i < 3 && phone.tailscale && !live && !_disposed; i++) {
      if (i == 0) notifyListeners();
      await retry();
    }
    if (_disposed) return;
    turning = false;
    tailscaleFailed = !phone.tailscale;
    _evaluate();
    notifyListeners();
  }

  /// Opens Tailscale on the phone, or its page in the store.
  static Future<void> openTailscale() async {
    try {
      await _net.invokeMethod<void>('tailscale');
    } on PlatformException {
      // Neither the app nor a browser: the card already says what is missing.
    }
  }

  void _networkIs(PhoneSide side) {
    _phoneIs(side);
    _hostsAt = DateTime(0);
    // The kept connections belong to the network before; what waits on them fails now and asks through the new one.
    api.disconnect();
    if (side.net != PhoneNet.none) _failures = 0;
    poll();
  }

  /// Asks for the state now; with [force] (pull to refresh) the PC also asks Anthropic for the plan.
  Future<void> poll({bool force = false}) async {
    final running = _running;
    if (_disposed) return;
    if (running == null) return _running = _ask(force).whenComplete(() => _running = null);
    _again = true;
    await running;
    if (force) await poll(force: true);
  }

  /// The person's own try: from the start, without waiting for one that hangs.
  Future<void> retry() {
    _failures = 0;
    api.disconnect();
    return poll();
  }

  Future<void> _ask(bool force) async {
    _next?.cancel();
    final asked = DateTime.now();
    final edits = _edits;
    _troubleSince ??= DateTime.now();
    _evaluate();
    try {
      final now = await api.state(refresh: force);
      if (_disposed) return;
      _failures = 0;
      _failed = false;
      _troubleSince = null;
      _everOnline = true;
      tailscaleFailed = false;
      lastSeen = DateTime.now();
      if (edits == _edits) {
        _accept(now);
      } else {
        _again = true;
      }
      onAnswer?.call();
      if (DateTime.now().difference(_hostsAt) > const Duration(minutes: 30)) unawaited(_askHosts());
    } on Object catch (e) {
      // Also an answer that makes no sense: whatever it is, it asks again.
      if (_disposed) return;
      if (e is ApiError && e.status == 401) {
        onRevoked?.call();
        return;
      }
      _failures++;
      _failed = true;
      _hostsAt = DateTime(0);
      await _askPhone();
      if (_disposed) return;
    }
    _evaluate();
    var wait = _again ? const Duration(milliseconds: 300) : Duration(seconds: pollDelay(_failures, foreground: foreground));
    // A try that took seconds to fail was already the wait: the PC is found soon after it is back.
    if (_failed && !_again) {
      wait -= DateTime.now().difference(asked);
      if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    }
    _again = false;
    _next = Timer(wait, poll);
  }

  /// The addresses in the QR stop working when the router gives the PC another, or the PC joins Tailscale later.
  Future<void> _askHosts() async {
    _hostsAt = DateTime.now();
    try {
      final hosts = mergeHosts(await api.hosts(), pc.hosts);
      if (_disposed || _forgotten.contains(pc.pin) || listEquals(hosts, pc.hosts)) return;
      pc.hosts = hosts;
      onHosts?.call();
    } on Object {
      // A PC from before this does not say them.
    }
  }

  void _accept(Json now) {
    final next = (now['sessions'] as List? ?? const []).cast<Json>();
    final missing = {for (final s in sessions) if (sessionPlace('${s['id']}', s['slot'], next) < 0) '${s['id']}'};
    final sure = _fromDisk || _missing.containsAll(missing);
    _missing = missing;
    if (!sure) {
      _again = true;
      return;
    }
    final text = jsonEncode(now);
    if (text == _text) return;
    _text = text;
    final before = _fromDisk ? null : state;
    _fromDisk = false;
    final old = sessions;
    state = now;
    _shutdown = (now['power'] as Json?)?['shutdown'] != null;
    unseen = unseenAfter(unseen, old, sessions, foreground ? _watching : null);
    // A PC from before the symbols only has the egg.
    EggCache.use(pc.pin, '${now['symbol'] ?? 'egg'}');
    onState?.call(before, now);
    final ids = {for (final s in sessions) '${s['id']}'};
    // After a /clear the window has a new conversation: what was being written there goes on in it. Another folder is
    // another session, opened in the place of a closed one.
    for (final s in old) {
      if (ids.contains('${s['id']}')) continue;
      final place = sessionPlace('${s['id']}', s['slot'], sessions);
      if (place >= 0 && sessions[place]['dir'] == s['dir']) _chats['${s['id']}']?.handOver(chat('${sessions[place]['id']}'));
    }
    _chats.removeWhere((id, chat) => !ids.contains(id) && !chat.shown);
    if (DateTime.now().difference(_savedAt) > const Duration(minutes: 1)) unawaited(_save());
    notifyListeners();
    // Once the phase says it is live.
    scheduleMicrotask(() => _preload(old));
  }

  // A chat opens with its messages already here: each one read once, and again when its session ends a turn.
  Future<void> _preload(List<Json> before) async {
    if (!foreground) return;
    final was = {for (final s in before) '${s['id']}': s['state']};
    for (final s in sessions) {
      final id = '${s['id']}';
      if (_disposed || !live) return;
      if (!chat(id).loaded || (was[id] != s['state'] && s['state'] == 'idle')) await chat(id).poll();
    }
  }

  void _evaluate() {
    final since = _troubleSince;
    final trouble = since == null ? null : DateTime.now().difference(since);
    final now = linkPhase(trouble: trouble, everOnline: _everOnline, failed: _failed, network: phone.net, internet: phone.internet, tailscaleOff: usesTailscale && !phone.tailscale, shutdown: _shutdown);
    _watch?.cancel();
    if (trouble != null && trouble < linkLost) {
      _watch = Timer((trouble < linkGrace ? linkGrace : linkLost) - trouble, _evaluate);
    }
    if (now == phase) return;
    final lost = phase != LinkPhase.connecting && phase != LinkPhase.online;
    phase = now;
    _backOver?.cancel();
    back = live && lost;
    if (back) {
      if (foreground) unawaited(HapticFeedback.lightImpact());
      _backOver = Timer(const Duration(seconds: 2), () {
        back = false;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  /// Presses something on the PC. [change] is how [part] of the state will be ('sound', 'power'): shown at once, and
  /// put back if the PC refuses; [arg] is what to set, where the PC takes it. The PC's message, if any.
  Future<({bool ok, String message})> act(String section, String id, {String? part, Json change = const {}, int? arg}) async {
    final before = state?[part];
    void show(Object? value) {
      if (part == null || state == null) return;
      _edits++;
      _text = '';
      state = {...state!, part: value};
      notifyListeners();
    }

    if (before is Json) show({...before, ...change});
    try {
      final answer = await api.action(section, id, arg);
      return (ok: true, message: '${answer['message'] ?? ''}');
    } on ApiError catch (e) {
      if (!_disposed && before is Json) show(before);
      return (ok: false, message: e.status == 0 ? S.noAnswer : e.message);
    } finally {
      _edits++;
      if (!_disposed && _running == null) {
        // The app playing music takes a moment to say it changed.
        _next?.cancel();
        _next = Timer(const Duration(milliseconds: 700), poll);
      }
    }
  }

  Chat chat(String id) => _chats.putIfAbsent(id, () => Chat(api, id));

  /// The session on screen, or null: what it ends is seen.
  void watch(String? id) {
    _watching = id;
    _look();
  }

  void _look() {
    if (_watching == null || !unseen.contains(_watching)) return;
    unseen = {...unseen}..remove(_watching);
    // Called while a page builds, too.
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  // In the cache folder: Android may drop it and does not back it up.
  static Future<File> _file(Pc pc) async => File('${(await getTemporaryDirectory()).path}/state-${pc.pin.substring(0, 16)}.json');

  Future<void> _load() async {
    try {
      final saved = jsonDecode(await (await _file(pc)).readAsString()) as Json;
      if (_disposed || state != null) return;
      state = saved['state'] as Json;
      _fromDisk = true;
      for (final MapEntry(:key, :value) in (saved['sections'] as Json? ?? const {}).entries) {
        sections.putIfAbsent(key, () => (value as List).cast<Json>());
      }
      lastSeen = DateTime.tryParse('${saved['at']}');
      EggCache.use(pc.pin, '${state!['symbol'] ?? 'egg'}');
      notifyListeners();
    } on Object {
      // The first time, or a file Android dropped.
    }
  }

  Future<void> _save() async {
    if (state == null || lastSeen == null) return;
    _savedAt = DateTime.now();
    final text = jsonEncode({'at': lastSeen!.toIso8601String(), 'state': state, 'sections': sections});
    try {
      final file = await _file(pc);
      if (!_forgotten.contains(pc.pin)) await file.writeAsString(text);
    } on Object {
      // No room: the app opens with nothing to show, as the first time.
    }
  }

  static Future<void> forget(Pc pc) async {
    _forgotten.add(pc.pin);
    try {
      await (await _file(pc)).delete();
    } on Object {
      // Never saved.
    }
  }
}

/// A session's messages, kept while the app lives, so going back to a chat shows it at once.
class Chat extends ChangeNotifier {
  Chat(this._api, this.id);

  final Api _api;
  final String id;
  List<Json> items = [];

  /// Sent from here and not in the transcript yet, as chat items; 'pending' until the PC has them.
  List<Json> outbox = [];

  /// The message being written, kept when the page closes: its text and the file picked with the clip.
  final input = TextEditingController();
  ({String name, Uint8List bytes})? file;

  /// The last prompt sent while the session works: Stop puts it back in the box to edit.
  String? lastSent;
  bool loaded = false;
  bool shown = false;
  int _offset = -1;
  bool _loading = false, _disposed = false;

  Future<void> poll() async {
    if (_loading || _disposed) return;
    _loading = true;
    try {
      final answer = await _api.messages(id, _offset);
      if (_disposed) return;
      final added = (answer['items'] as List? ?? []).cast<Json>();
      _offset = (answer['offset'] as num?)?.toInt() ?? _offset;
      final first = !loaded;
      loaded = true;
      if (added.isEmpty && answer['reset'] != true && !first) return;
      items = mergeMessages(items, answer);
      if (outbox.isNotEmpty) {
        // One the PC wrote another way in the transcript is not left hanging. One it never confirmed goes back to the box.
        final old = DateTime.now().toUtc().subtract(const Duration(minutes: 10)).toIso8601String();
        final left = outboxLeft(outbox, added, history: first || answer['reset'] == true);
        bool over(Json o) => (o['pending'] != true || o['doubt'] != null) && '${o['at']}'.compareTo(old) <= 0;
        outbox = [for (final o in left) if (!over(o)) o];
        final unsent = [for (final o in left) if (over(o) && '${o['doubt'] ?? ''}'.isNotEmpty) '${o['doubt']}'];
        if (unsent.isNotEmpty) input.text = [...unsent, if (input.text.isNotEmpty) input.text].join('\n');
      }
      notifyListeners();
    } on ApiError {
      // The link says the PC is unreachable.
    } finally {
      _loading = false;
    }
  }

  /// What was being written, for the conversation that takes this one's place.
  void handOver(Chat next) {
    if (next.input.text.isNotEmpty || next.file != null) return;
    next.input.value = input.value;
    next.file = file;
  }

  /// Shows the message at once; an ApiError takes it back, unless the PC may have it ([ApiError.sent]): the transcript
  /// says, and sending it again could have it there twice.
  Future<void> send(String text, ({String name, Uint8List bytes})? file) async {
    final shownText = [if (text.isNotEmpty) text, if (file != null) '$attachmentMark ${file.name}'].join('\n');
    final item = <String, dynamic>{'role': 'user', 'text': shownText, 'at': DateTime.now().toUtc().toIso8601String(), 'pending': true};
    outbox = [...outbox, item];
    // A command (/clear, /model...) and the number of a menu's option are not in the transcript as they were written:
    // nothing would take their place.
    final unwritten = file == null && RegExp(r'^(/|\d$)').hasMatch(text);
    notifyListeners();
    try {
      await (file == null ? _api.prompt(id, text) : _api.upload(id, file.name, file.bytes, text));
      if (_disposed) return;
      outbox = [for (final o in outbox) if (!identical(o, item)) o else if (!unwritten) {...o}..remove('pending')];
      notifyListeners();
      unawaited(poll());
    } on ApiError catch (e) {
      outbox = [for (final o in outbox) if (!identical(o, item)) o else if (e.sent && !unwritten) {...o, 'doubt': text}];
      if (!_disposed) notifyListeners();
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    input.dispose();
    super.dispose();
  }
}
