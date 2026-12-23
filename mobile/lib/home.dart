// One PC in three tabs: its sessions, its sound and the PC itself. Holds the connection (PcLink) and what happens with
// the app behind: the notification, the ring when an agent speaks, the voice notes, the home screen widgets and what is
// said to the headphones.
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'call.dart';
import 'dictate.dart';
import 'home_widgets.dart';
import 'link.dart';
import 'link_view.dart';
import 'listen.dart';
import 'notify.dart';
import 'pc_tab.dart';
import 'session.dart';
import 'sessions_tab.dart';
import 'sound.dart';
import 'store.dart';
import 'strings.dart';
import 'ui.dart';
import 'voices.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.pc, required this.choice, required this.onRevoked});

  final Pc pc;
  final PcChoice choice;
  final VoidCallback onRevoked;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late PcLink _link;
  int _tab = 0;

  PcLink _open() {
    final link = PcLink(widget.pc);
    Set<String>? before;
    link
      ..onRevoked = widget.onRevoked
      ..onState = _news
      ..onHosts = (() => unawaited(savePcs(widget.choice.pcs)))
      ..onAnswer = (() {
        if (link.state case final state?) unawaited(HomeWidgets.instance.feed(link.api, state, link.unseen));
        // The voice notes are saved on the phone as soon as the PC has them, whichever screen is open. A session is closed
        // (and its notes deleted) when two answers in a row lack it: the PC lists none if it can't read its file once.
        final open = {for (final s in link.sessions) '${s['id']}'};
        if (before != null) unawaited(VoiceStore.instance.sync(link.api, {...before!, ...open}, newest: link.state?['voice'] as String?));
        before = open;
      })
      // Not in the background, where Android freezes the app and its requests only look lost.
      ..addListener(() {
        if (link.lost && link.foreground) unawaited(HomeWidgets.instance.offline());
      })
      ..start();
    SessionNotification.instance.update(link.api, const []);
    unawaited(VoiceStore.instance.open(widget.pc));
    return link;
  }

  @override
  void initState() {
    super.initState();
    _link = _open();
    unawaited(Dictation.instance.attach(() => _link.api));
    unawaited(HomeWidgets.instance.attach(() => _link.api, _openFromWidget));
    unawaited(loadAlertMode());
    VoiceStore.instance.onNew = (note) {
      if (alertMode.value == 'speak' && !Call.instance.active && !Dictation.instance.active) unawaited(VoicePlayer.instance.announce(note));
    };
    SessionNotification.instance.onAnswer = _answer;
    PcListener.instance.onEnd = (error) {
      if (mounted) say(ScaffoldMessenger.of(context), '${S.listenEnded} $error'.trim());
    };
  }

  @override
  void didUpdateWidget(Home old) {
    super.didUpdateWidget(old);
    if (old.pc == widget.pc) return;
    // The sound heard here is the other PC's.
    if (PcListener.instance.active) unawaited(PcListener.instance.stop());
    final before = _link;
    _link = _open();
    _tab = 0;
    // What listens to it lets go of it in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
  }

  @override
  void dispose() {
    SessionNotification.instance.onAnswer = null;
    SessionNotification.instance.stop();
    VoiceStore.instance.onNew = null;
    Dictation.instance.detach();
    HomeWidgets.instance.detach();
    PcListener.instance.onEnd = null;
    unawaited(PcListener.instance.stop());
    _link.dispose();
    super.dispose();
  }

  // A session that starts to speak rings, when the person asked for it (Sonido > Cuando un agente termine).
  void _news(Json? before, Json now) {
    final sessions = (now['sessions'] as List? ?? const []).cast<Json>();
    SessionNotification.instance.update(_link.api, sessions);
    if (alertMode.value != 'ring' || before == null || Call.instance.active || Dictation.instance.active) return;
    final was = {for (final s in (before['sessions'] as List? ?? const []).cast<Json>()) '${s['id']}': s['state']};
    for (final s in sessions) {
      // shortcut: seen by the 2-second poll, so a line spoken in under 2 s may not ring; push from the PC if that bites.
      if (s['state'] == 'speaking' && was['${s['id']}'] != 'speaking' && s['canWrite'] == true) {
        unawaited(SessionNotification.instance.ring('${s['id']}', '${s['name']}'));
      }
    }
  }

  /// A session tapped in a widget: its chat, as from the list.
  Future<void> _openFromWidget(String session) async {
    if (!mounted) return;
    bool listed() => _link.sessions.any((s) => '${s['id']}' == session);
    final navigator = Navigator.of(context)..popUntil((route) => route.isFirst);
    setState(() => _tab = 0);
    if (!listed()) await _link.poll();
    // They may have gone somewhere else meanwhile.
    if (!mounted || !listed() || _tab != 0 || navigator.canPop()) return;
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => SessionScreen(link: _link, id: session))));
  }

  /// A ring answered: the call with that session starts by reading what it said.
  Future<void> _answer(String id) async {
    // The call's microphone only starts with the app on screen, and the tap is still bringing it there.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      final resumed = Completer<void>();
      final listener = AppLifecycleListener(onResume: resumed.complete);
      await resumed.future.timeout(const Duration(seconds: 10), onTimeout: () {});
      listener.dispose();
    }
    final session = _link.sessions.where((s) => '${s['id']}' == id).firstOrNull;
    if (mounted && session != null) await openCall(context, _link, session, answering: true);
  }

  Widget _header(String title, {Widget? action}) => SliverPersistentHeader(
        pinned: true,
        delegate: LargeHeader(
          title: title,
          top: MediaQuery.paddingOf(context).top,
          below: LinkLine(link: _link, onTap: () => showPcSheet(context, _link, widget.choice)),
          action: action,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tabs = [
      SessionsTab(link: _link, header: _header(S.sessions, action: NewSessionButton(link: _link))),
      SoundTab(link: _link, header: _header(S.sound)),
      PcTab(link: _link, header: _header('PC')),
    ];
    return Scaffold(
      body: Column(children: [
        Expanded(
          child: IndexedStack(
            index: _tab,
            // The ones behind stay as they were left, still.
            children: [for (final (i, tab) in tabs.indexed) TickerMode(enabled: i == _tab, child: tab)],
          ),
        ),
        SoundBar(link: _link, onSoundTab: _tab == 1, onOpen: () => setState(() => _tab = 1)),
      ]),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant, width: 0.5))),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(
              icon: Unseen(link: _link, child: const Icon(Icons.forum_outlined)),
              selectedIcon: Unseen(link: _link, child: const Icon(Icons.forum)),
              label: S.sessions,
            ),
            NavigationDestination(icon: const Icon(Icons.volume_up_outlined), selectedIcon: const Icon(Icons.volume_up), label: S.sound),
            const NavigationDestination(icon: Icon(Icons.computer_outlined), selectedIcon: Icon(Icons.computer), label: 'PC'),
          ],
        ),
      ),
    );
  }
}

/// How many sessions finished something nobody has looked at.
class Unseen extends StatelessWidget {
  const Unseen({super.key, required this.link, required this.child});

  final PcLink link;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: link,
      builder: (context, child) => Badge(
        isLabelVisible: link.unseen.isNotEmpty,
        label: Text('${link.unseen.length}'),
        backgroundColor: scheme.primary,
        textColor: scheme.onPrimary,
        child: child,
      ),
      child: child,
    );
  }
}
