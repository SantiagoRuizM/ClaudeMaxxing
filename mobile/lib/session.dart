// The open sessions, one page each: a swipe or an icon at the bottom goes from one to the next. Each page is its
// conversation, read from the transcript while it is on screen, and the box to write to it.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'api.dart';
import 'call.dart';
import 'call_page.dart';
import 'chat.dart';
import 'chat_style.dart';
import 'ears.dart';
import 'eggs.dart';
import 'files.dart';
import 'items.dart';
import 'link.dart';
import 'link_view.dart';
import 'logic.dart';
import 'strings.dart';
import 'ui.dart';
import 'voices.dart';

String stateLabel(String state) => state == 'thinking' ? S.thinking : state == 'speaking' ? S.speaking : S.idle;

Color sessionColor(BuildContext context, Json session) => hexColor('${session['color']}') ?? Theme.of(context).colorScheme.primary;

/// The call with a session: started if there is none, and shown.
Future<void> openCall(BuildContext context, PcLink link, Json session, {bool answering = false}) async {
  final call = Call.instance;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final color = sessionColor(context, session);
  if (!call.active && !await call.start(link.api, '${session['id']}', '${session['name']}', answering: answering)) {
    say(messenger, S.callFailed);
    return;
  }
  if (navigator.mounted) await navigator.push(MaterialPageRoute<void>(builder: (_) => CallPage(color: color)));
}

class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key, required this.link, required this.id});

  final PcLink link;
  final String id;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  PcLink get _link => widget.link;
  late List<Json> _sessions = _link.sessions;
  late int _at = _sessions.indexWhere((s) => '${s['id']}' == widget.id).clamp(0, _sessions.length);
  late final _pages = PageController(initialPage: _at);
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _link.addListener(_changed);
    _link.watch(widget.id);
  }

  @override
  void dispose() {
    _link.removeListener(_changed);
    _link.watch(null);
    _pages.dispose();
    super.dispose();
  }

  void _changed() {
    if (_gone || !mounted) return;
    final now = _link.sessions;
    final shown = _at < _sessions.length ? _sessions[_at] : null;
    final place = shown == null ? -1 : sessionPlace('${shown['id']}', shown['slot'], now);
    if (place < 0) {
      _gone = true;
      say(ScaffoldMessenger.of(context), S.sessionGone);
      final route = ModalRoute.of(context)!;
      route.isCurrent ? Navigator.of(context).pop() : Navigator.of(context).removeRoute(route);
      return;
    }
    final moved = place != _at;
    setState(() {
      _sessions = now;
      _at = place;
    });
    _link.watch('${now[place]['id']}');
    if (moved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) _pages.jumpToPage(_at);
      });
    }
  }

  void _show(int page) {
    if (page == _at) return;
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _at = page);
    _link.watch('${_sessions[page]['id']}');
  }

  Json get _session => _sessions[_at];

  // Esc on the PC stops the turn; the prompt that started it comes back to the box, to edit and send again.
  Future<void> _stop() async {
    final messenger = ScaffoldMessenger.of(context);
    final chat = _link.chat('${_session['id']}');
    try {
      await _link.api.stop(chat.id);
      final last = chat.lastSent;
      chat.lastSent = null;
      if (chat.input.text.trim().isEmpty && last != null && last.isNotEmpty) {
        chat.input.value = TextEditingValue(text: last, selection: TextSelection.collapsed(offset: last.length));
      }
      say(messenger, S.stopped);
      unawaited(_link.poll());
    } on ApiError catch (e) {
      say(messenger, e.message);
    }
  }

  // The PC closes the session's terminal; the next state drops its page.
  Future<void> _close() async {
    final messenger = ScaffoldMessenger.of(context);
    final id = '${_session['id']}';
    if (!await confirm(context, S.closeSessionAsk('${_session['name']}'), yes: S.closeSession, no: S.cancel, danger: true)) return;
    try {
      await _link.api.close(id);
      unawaited(_link.poll());
    } on ApiError catch (e) {
      say(messenger, e.message);
    }
  }

  Future<void> _details() {
    final status = _session['status'] as Map? ?? const {};
    final cost = status['cost'];
    final used = status['context'];
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => onSheet(
        context,
        '${_session['name']}${'${_session['role']}'.isEmpty ? '' : ' · ${_session['role']}'}',
        Group(footer: '${_session['dir'] ?? ''}', children: [
          for (final (label, value) in [
            (S.folder, '${status['folder'] ?? _session['folder']}'),
            (S.branch, '${status['branch'] ?? ''}'),
            (S.worktree, '${status['worktree'] ?? ''}'),
            (S.environment, '${status['env'] ?? ''}'),
            (S.model, '${status['model'] ?? ''} ${status['effort'] ?? ''}'.trim()),
            (S.contextUsed, used is num ? '${used.round()} %' : ''),
            (S.promptCache, '${status['cache'] ?? ''}'),
            (S.cost, cost is num ? '\$${cost.toStringAsFixed(2)}' : ''),
            (S.elapsed, '${status['elapsed'] ?? ''}'),
          ])
            if (value.isNotEmpty) Cell(title: label, value: value),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = _session;
    final color = sessionColor(context, session);
    final state = '${session['state']}';
    final canWrite = session['canWrite'] == true;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 0,
        toolbarHeight: 66,
        title: _Title(link: _link, session: session, onTap: _details),
        actions: [
          if (canWrite && state == 'thinking')
            IconButton(
              tooltip: S.stopTurn,
              onPressed: _link.live ? _stop : null,
              icon: const Icon(Icons.stop_circle_outlined),
              color: theme.colorScheme.error,
            )
          else
            ListenableBuilder(
              listenable: Call.instance,
              builder: (context, _) {
                final here = Call.instance.active && Call.instance.session == '${session['id']}';
                return IconButton(
                  tooltip: here ? S.backToCall : canWrite ? S.callSession : S.cannotWrite,
                  onPressed: here || (canWrite && _link.live) ? () => openCall(context, _link, session) : null,
                  icon: Icon(here ? Icons.phone_in_talk : Icons.call_outlined),
                  color: here ? okColor(context) : null,
                );
              },
            ),
          PopupMenuButton<VoidCallback>(
            tooltip: S.more,
            icon: const Icon(Icons.more_horiz),
            position: PopupMenuPosition.under,
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              _item(Icons.info_outline, S.details, _details),
              if (state == 'thinking') _item(Icons.call_outlined, S.callSession, () => openCall(context, _link, session), enabled: canWrite && _link.live),
              _item(Icons.graphic_eq, S.voiceNotes, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VoiceNotesPage(sessionColor: color)))),
              _item(Icons.palette_outlined, S.chatStyle, () => showChatStyleSheet(context, color)),
              const PopupMenuDivider(),
              _item(Icons.close, S.closeSession, _close, enabled: _link.live, danger: true),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        LinkCard(link: _link, margin: const EdgeInsets.fromLTRB(12, 0, 12, 10)),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: _sessions.length,
            onPageChanged: _show,
            // By slot: a /clear, which gives the window a new conversation, keeps its page.
            findChildIndexCallback: (key) {
              final i = _sessions.indexWhere((s) => ValueKey(s['slot'] ?? s['id']) == key);
              return i < 0 ? null : i;
            },
            itemBuilder: (context, i) => SessionPage(
              key: ValueKey(_sessions[i]['slot'] ?? _sessions[i]['id']),
              link: _link,
              session: _sessions[i],
              active: i == _at,
            ),
          ),
        ),
        // Out of the way while writing.
        if (_sessions.length > 1 && !keyboard) _Switcher(link: _link, sessions: _sessions, at: _at, onTap: (i) => _pages.animateToPage(i, duration: const Duration(milliseconds: 260), curve: Curves.easeOut)),
        if (!keyboard) SizedBox(height: MediaQuery.viewPaddingOf(context).bottom),
      ]),
    );
  }

  PopupMenuItem<VoidCallback> _item(IconData icon, String label, VoidCallback run, {bool enabled = true, bool danger = false}) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return PopupMenuItem(
      value: run,
      enabled: enabled,
      child: Row(children: [Icon(icon, size: 21, color: color), const SizedBox(width: 14), Text(label, style: TextStyle(color: enabled ? color : null))]),
    );
  }
}

/// The session's name over its statusline: what it does and where, then model (effort), context, cost and time.
class _Title extends StatelessWidget {
  const _Title({required this.link, required this.session, required this.onTap});

  final PcLink link;
  final Json session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 12, height: 1.25);
    final state = '${session['state']}';
    final status = statusParts(session['status']);
    final place = status == null || status.place.isEmpty ? '${session['folder']}' : status.place;
    // Without the PC, what it was doing is no news: the connection is.
    final (doing, tint) = link.live
        ? (stateLabel(state), state == 'idle' ? small?.color : sessionColor(context, session))
        : (linkLabel(link), linkColor(context, link));
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Row(children: [
        Egg(api: link.api, color: '${session['color']}', state: link.live ? state : 'idle', size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${session['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text.rich(
              TextSpan(style: small, children: [
                TextSpan(text: doing, style: TextStyle(color: tint, fontWeight: FontWeight.w600)),
                TextSpan(text: ' · $place'),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (status != null && status.model.isNotEmpty) Text(status.model, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

/// Every open session's icon, moving as it works, the one on screen on a tile; a dot on the ones waiting for a look.
class _Switcher extends StatelessWidget {
  const _Switcher({required this.link, required this.sessions, required this.at, required this.onTap});

  final PcLink link;
  final List<Json> sessions;
  final int at;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 52,
      alignment: Alignment.center,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, s) in sessions.indexed)
            Semantics(
              button: true,
              selected: i == at,
              label: '${s['name']}',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 48,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == at ? scheme.surfaceContainerHigh : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: i == at ? sessionColor(context, s) : Colors.transparent, width: 2),
                  ),
                  child: Badge(
                    isLabelVisible: link.unseen.contains('${s['id']}'),
                    backgroundColor: scheme.primary,
                    smallSize: 9,
                    child: Egg(api: link.api, color: '${s['color']}', state: link.live ? '${s['state']}' : 'idle', size: 30),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class SessionPage extends StatefulWidget {
  const SessionPage({super.key, required this.link, required this.session, required this.active});

  final PcLink link;
  final Json session;
  final bool active;

  @override
  State<SessionPage> createState() => _SessionPageState();
}

enum _AttachmentSource { camera, gallery, document, audio }

class _SessionPageState extends State<SessionPage> with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  late Chat _chat = _open();
  final _list = GlobalKey<ChatViewState>();
  // The same widget while its look is the same, so a new state of the PC does not draw the conversation again.
  Widget? _pane;
  Color? _paneColor;
  bool _sending = false;
  bool _attaching = false;
  bool _listening = false;
  bool _startingDictation = false;
  late final AnimationController _micPulse;
  static final _speech = SpeechToText();
  static const _mic = MethodChannel('claudemaxxing/mic');
  static Ears? _ears; // the PC writes this dictation, not Android's recognizer
  static _SessionPageState? _dictating;
  static const _maxAttachmentBytes = 25 * 1024 * 1024;
  Timer? _timer;
  // The PC's commands (GET /commands), read the first time a "/" is typed.
  List<Json>? _commands;
  bool _loadingCommands = false;

  Api get _api => widget.link.api;
  String get _id => '${widget.session['id']}';
  bool get _works => widget.session['state'] == 'thinking';

  @override
  bool get wantKeepAlive => true;

  Chat _open() => widget.link.chat(_id)
    ..shown = true
    ..input.addListener(_loadCommands);

  void _leave(Chat chat) => chat
    ..shown = false
    ..input.removeListener(_loadCommands);

  @override
  void initState() {
    super.initState();
    _micPulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 650), lowerBound: 0.8, upperBound: 1);
    _chat.poll();
    _sync();
  }

  Future<void> _loadCommands() async {
    if (_commands != null || _loadingCommands || !_chat.input.text.startsWith('/')) return;
    _loadingCommands = true;
    try {
      final commands = await _api.commands();
      if (mounted) setState(() => _commands = commands);
    } on ApiError {
      // Tried again on the next keystroke.
    } finally {
      _loadingCommands = false;
    }
  }

  void _pickCommand(String name) {
    _chat.input.value = TextEditingValue(text: '$name ', selection: TextSelection.collapsed(offset: name.length + 1));
  }

  @override
  void didUpdateWidget(SessionPage old) {
    super.didUpdateWidget(old);
    // After a /clear, the window's new conversation.
    if (old.session['id'] != widget.session['id']) {
      _leave(_chat);
      _chat = _open();
      _pane = null;
      _chat.poll();
    }
    if (old.active != widget.active || old.session['state'] != widget.session['state']) _sync();
    if (old.session['state'] == 'thinking' && !_works) _chat.lastSent = null;
    if (_dictating == this && (!widget.active || widget.session['canWrite'] != true)) _cancelDictation();
  }

  // Every second while it works, every 2 otherwise.
  void _sync() {
    _timer?.cancel();
    _timer = widget.active
        ? Timer.periodic(Duration(seconds: _works ? 1 : 2), (_) {
            if (widget.link.live && widget.link.foreground) _chat.poll();
          })
        : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancelDictation();
    _micPulse.dispose();
    _leave(_chat);
    super.dispose();
  }

  Future<void> _send() async {
    final chat = _chat;
    final text = chat.input.text.trim();
    final file = chat.file;
    if ((text.isEmpty && file == null) || _sending || _attaching || !widget.link.live || widget.session['canWrite'] != true) return;
    unawaited(HapticFeedback.lightImpact());
    chat.input.clear();
    chat.file = null;
    setState(() => _sending = true);
    final sent = chat.send(text, file);
    unawaited(_list.currentState?.toEnd());
    try {
      await sent;
      chat.lastSent = text;
      unawaited(widget.link.poll());
    } on ApiError catch (e) {
      // Unconfirmed, it is in the chat (a menu's number is nowhere: again, it could answer the next menu). A command never
      // shows in the chat, so it goes back to the box as well.
      if (e.sent && (file != null || !text.startsWith('/'))) {
        chat.lastSent = text;
        return _showMessage(S.notConfirmed);
      }
      // Back in the box, before what was written meanwhile.
      final later = chat.input.text;
      final back = [text, later].where((p) => p.isNotEmpty).join('\n');
      chat.input.value = TextEditingValue(text: back, selection: TextSelection.collapsed(offset: back.length));
      chat.file ??= file;
      _showMessage(e.sent ? S.notConfirmed : e.status == 0 ? S.notSent : e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showMessage(String message) {
    if (mounted) say(ScaffoldMessenger.of(context), message);
  }

  Future<void> _attach() async {
    setState(() => _attaching = true);
    try {
      final source = await showModalBottomSheet<_AttachmentSource>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (source, icon, label) in [
              (_AttachmentSource.camera, Icons.photo_camera, S.camera),
              (_AttachmentSource.gallery, Icons.photo_library, S.gallery),
              (_AttachmentSource.document, Icons.description, S.document),
              (_AttachmentSource.audio, Icons.audiotrack, S.audio),
            ])
              ListTile(leading: Icon(icon), title: Text(label),
                onTap: () => Navigator.pop(context, source)),
          ]),
        ),
      );
      if (source == null || !mounted) return;
      final String name;
      final Uint8List bytes;
      if (source == _AttachmentSource.camera || source == _AttachmentSource.gallery) {
        final photo = await ImagePicker().pickImage(
          source: source == _AttachmentSource.camera ? ImageSource.camera : ImageSource.gallery,
          imageQuality: source == _AttachmentSource.camera ? 85 : null,
        );
        if (photo == null) return;
        // Every photo goes through the crop screen: Done without changes sends it whole, back cancels it.
        final cropped = await ImageCropper().cropImage(
          sourcePath: photo.path,
          // Screenshots stay PNG so their text stays sharp.
          compressFormat: photo.name.toLowerCase().endsWith('.png') ? ImageCompressFormat.png : ImageCompressFormat.jpg,
          uiSettings: [
            AndroidUiSettings(toolbarTitle: S.cropImage, lockAspectRatio: false, initAspectRatio: CropAspectRatioPreset.original),
          ],
        );
        if (cropped == null) return;
        name = cropped.path.split('/').last;
        bytes = await cropped.readAsBytes();
      } else {
        final selection = await FilePicker.platform.pickFiles(
          type: source == _AttachmentSource.audio ? FileType.audio : FileType.any,
          withData: true,
        );
        if (selection == null) return;
        final file = selection.files.single;
        name = file.name;
        if (file.size > _maxAttachmentBytes) {
          _showMessage(S.attachmentTooLarge);
          return;
        }
        bytes = file.bytes ?? await File(file.path!).readAsBytes();
      }
      if (bytes.length > _maxAttachmentBytes) {
        _showMessage(S.attachmentTooLarge);
        return;
      }
      _chat.file = (name: name, bytes: bytes);
    } catch (error) {
      _showMessage(S.attachmentError(error));
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  void _cancelDictation() {
    if (_dictating != this) return;
    _dictating = null;
    _micPulse.stop();
    _listening = false;
    _startingDictation = false;
    if (_ears != null) {
      _closeEars();
    } else {
      unawaited(_speech.cancel());
    }
  }

  static void _closeEars() {
    _ears?.cancel();
    _ears = null;
    unawaited(_mic.invokeMethod('stop'));
  }

  Future<void> _dictateThroughPc(String language) async {
    final ears = _ears = Ears(_api, language, onText: _showDictated);
    _mic.setMethodCallHandler((call) async => call.method == 'audio' ? _ears?.add(call.arguments as Uint8List) : _ears?.cancel());
    unawaited(ears.result.then((heard) {
      if (!identical(_ears, ears)) return;
      _closeEars();
      _dictating?._finishDictation(failed: !heard.ok);
    }));
    if (await _mic.invokeMethod<bool>('start') != true) return ears.cancel();
    if (!identical(_ears, ears)) {
      // Left while Android asked for the permission.
      if (_ears == null) unawaited(_mic.invokeMethod('stop'));
      return;
    }
    _micPulse.repeat(reverse: true);
    setState(() => _listening = true);
  }

  void _showDictated(String text) {
    if (_dictating != this) return;
    _chat.input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  Future<void> _toggleDictation() async {
    if (_listening) {
      if (_ears != null) return _ears!.finish();
      try {
        await _speech.stop();
      } catch (_) {
        if (_dictating == this) _finishDictation(failed: true);
      }
      return;
    }
    if (_dictating != null) return;
    _dictating = this;
    setState(() => _startingDictation = true);
    try {
      final language = await Ears.language(_api);
      if (_dictating != this) return;
      if (language != null) return await _dictateThroughPc(language);
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == SpeechToText.doneStatus) _dictating?._finishDictation();
        },
        onError: (_) => _dictating?._finishDictation(failed: true),
      );
      if (_dictating != this) return;
      if (!available) {
        _finishDictation(failed: true);
        return;
      }
      // The phone's language, not the recognizer's default (often en-US on a Spanish phone).
      final offered = (await _speech.locales()).map((l) => l.localeId).toList();
      final phoneTag = WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();
      final locale = pickDictationLocale(offered, phoneTag, (await _speech.systemLocale())?.localeId);
      if (_dictating != this) return;
      _micPulse.repeat(reverse: true);
      setState(() => _listening = true);
      await _speech.listen(
        // speech_to_text 6 reads the locale from here, not from the options; Google's recognizer takes es-US, and
        // silently falls back to en-US for es_US.
        localeId: locale?.replaceAll('_', '-'),
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
        onResult: (result) => _showDictated(result.recognizedWords),
      );
    } catch (_) {
      if (_dictating == this) _finishDictation(failed: true);
    } finally {
      if (mounted) setState(() => _startingDictation = false);
    }
  }

  void _finishDictation({bool failed = false}) {
    _dictating = null;
    if (!mounted) return;
    _micPulse.stop();
    setState(() => _listening = false);
    if (failed) _showMessage(S.dictationError);
  }

  Widget _conversation(BuildContext context, Color color) {
    if (_pane != null && _paneColor == color) return _pane!;
    _paneColor = color;
    final chat = _chat;
    return _pane = ListenableBuilder(
      listenable: Listenable.merge([chat, VoiceStore.instance.notes]),
      builder: (context, _) => ChatView(
        key: _list,
        items: [
          ...withVoices(chat.items, [for (final n in VoiceStore.instance.of(chat.id)) {'role': 'voice', 'at': n.at, 'note': n}]),
          ...chat.outbox,
        ],
        sessionColor: color,
        emptyText: chat.loaded ? S.emptyChat : '',
        onOpenFile: (f) => openPcFile(context, _api, '${f['id']}', '${f['name']}', '${f['mime']}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final color = sessionColor(context, widget.session);
    return Column(children: [
      Expanded(child: _conversation(context, color)),
      if (widget.session['canWrite'] == true) ...[
        _commandList(theme, color),
        if (_chat.file != null) _attachment(_chat.file!),
        _composer(theme),
      ] else
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Text(S.cannotWrite, textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
    ]);
  }

  Widget _commandList(ThemeData theme, Color color) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: _chat.input,
        builder: (context, value, _) {
          final found = matchCommands(_commands ?? const [], value.text);
          if (found.isEmpty) return const SizedBox.shrink();
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: Material(
              color: theme.colorScheme.surfaceContainer,
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final c in found)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      title: Text('${c['name']}', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                      subtitle: '${c['text'] ?? ''}'.isEmpty ? null : Text('${c['text']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => _pickCommand('${c['name']}'),
                    ),
                ],
              ),
            ),
          );
        },
      );

  Widget _attachment(({String name, Uint8List bytes}) file) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 0),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: attachmentIcon(file.name) == Icons.image_outlined
                ? Image.memory(file.bytes, width: 56, height: 56, cacheWidth: 200, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined))
                : Icon(attachmentIcon(file.name), size: 40),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          IconButton(tooltip: S.removeAttachment, onPressed: () => setState(() => _chat.file = null), icon: const Icon(Icons.close)),
        ]),
      );

  Widget _composer(ThemeData theme) {
    final live = widget.link.live;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 8, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        IconButton(
          tooltip: S.attach,
          onPressed: _attaching || _sending || _startingDictation || _listening ? null : _attach,
          icon: const Icon(Icons.add_circle_outline, size: 27),
        ),
        Expanded(
          child: ValueListenableBuilder<ChatStyle>(
            valueListenable: chatStyle,
            builder: (context, style, _) => TextField(
              controller: _chat.input,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.newline,
              style: TextStyle(fontSize: style.fontSize.clamp(15, 22).toDouble()),
              decoration: InputDecoration(
                hintText: live ? S.writeTo('${widget.session['name']}') : S.writeOffline,
                hintStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w400),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainer,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                isDense: true,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _chat.input,
          builder: (context, value, _) {
            final mic = _listening || (value.text.trim().isEmpty && _chat.file == null);
            return IconButton.filled(
              tooltip: _listening ? S.stopDictation : mic ? S.dictate : S.send,
              style: _listening ? IconButton.styleFrom(backgroundColor: theme.colorScheme.error, foregroundColor: theme.colorScheme.onError) : null,
              onPressed: _attaching || _startingDictation || (!mic && (_sending || !live)) ? null : mic ? _toggleDictation : _send,
              icon: _listening ? ScaleTransition(scale: _micPulse, child: const Icon(Icons.mic)) : Icon(mic ? Icons.mic : Icons.arrow_upward),
            );
          },
        ),
      ]),
    );
  }
}
