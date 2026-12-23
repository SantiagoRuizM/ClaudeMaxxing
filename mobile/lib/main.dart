// ClaudeMaxxing for the phone: pairs with the ClaudeMaxxing tray on a Windows PC by QR and shows its open Claude Code
// sessions, its sound and its settings. See README > Phone app, and lib\mobile.ps1 in the repo for the PC side.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat_style.dart';
import 'home.dart';
import 'home_widgets.dart';
import 'link.dart';
import 'link_view.dart';
import 'notify.dart';
import 'pair_screen.dart';
import 'store.dart';
import 'strings.dart';
import 'ui.dart';
import 'update.dart';
import 'voices.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadChatStyle();
  runApp(const ClaudeMaxxingApp());
}

/// Widgets.kt runs this, instead of main and with nothing on screen, for the widgets' news.
@pragma('vm:entry-point')
Future<void> widgetMain() {
  WidgetsFlutterBinding.ensureInitialized();
  return HomeWidgets.instance.alone();
}

class ClaudeMaxxingApp extends StatelessWidget {
  const ClaudeMaxxingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClaudeMaxxing',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      // The tabs have no app bar to say how the status bar's icons are drawn.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
        child: child!,
      ),
      home: const Root(),
    );
  }
}

class Root extends StatefulWidget {
  const Root({super.key});

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> with WidgetsBindingObserver {
  static const _currentKey = 'currentPc';
  List<Pc>? _pcs;
  int _current = 0;
  DateTime? _updateCheckedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SessionNotification.instance.requestPermission();
      _checkUpdate();
    });
    _load();
  }

  Future<void> _load() async {
    final pcs = await loadPcs();
    // The PC on screen the last time.
    final last = await readSetting(_currentKey);
    if (!mounted) return;
    setState(() {
      _pcs = pcs;
      final at = pcs.indexWhere((p) => p.pin == last);
      _current = at < 0 ? 0 : at;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The app can stay alive for days behind its notification: also on coming back to it, every 6 hours at most.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkUpdate();
  }

  Future<void> _checkUpdate() async {
    final last = _updateCheckedAt;
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 6)) return;
    _updateCheckedAt = DateTime.now();
    appUpdate.value = await findUpdate() ?? appUpdate.value;
  }

  void _show(List<Pc> pcs, Pc? pc) {
    // The screens of the PC before go with it.
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() {
      _pcs = pcs;
      _current = pc == null ? 0 : pcs.indexOf(pc);
    });
    if (pc != null) unawaited(writeSetting(_currentKey, pc.pin));
  }

  Future<void> _add() async {
    final pc = await Navigator.of(context).push<Pc>(MaterialPageRoute(builder: (_) => const PairScreen()));
    if (pc == null) return;
    final pcs = [...?_pcs?.where((p) => p.pin != pc.pin), pc];
    await savePcs(pcs);
    if (mounted) _show(pcs, pc);
  }

  Future<void> _forget(Pc pc, {bool tellPc = true}) async {
    // Unreachable, the PC keeps the device until it is revoked there; nobody waits for it here.
    if (tellPc) unawaited(_unpair(pc));
    unawaited(PcLink.forget(pc));
    // Not when the PC revokes the phone: nobody was asked, and pairing again finds them.
    if (tellPc) unawaited(VoiceStore.instance.forget(pc));
    final pcs = [...?_pcs?.where((p) => p != pc)];
    await savePcs(pcs);
    await HomeWidgets.instance.clear();
    if (mounted) _show(pcs, pcs.firstOrNull);
  }

  Future<void> _unpair(Pc pc) async {
    final api = Api(pc);
    try {
      await api.unpair();
    } on ApiError {
      // See _forget.
    } finally {
      api.disconnect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pcs = _pcs;
    if (pcs == null) return const Scaffold();
    if (pcs.isEmpty) return _Welcome(onAdd: _add);
    final pc = pcs[_current.clamp(0, pcs.length - 1)];
    return Home(
      pc: pc,
      choice: PcChoice(pcs: pcs, onPick: (p) => _show(pcs, p), onAdd: _add, onForget: _forget),
      onRevoked: () {
        say(ScaffoldMessenger.of(context), S.revoked);
        _forget(pc, tellPc: false);
      },
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget point(IconData icon, String tint, String title, String help) => Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TileIcon(icon, tint),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(help, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
              ]),
            ),
          ]),
        );
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
                child: Column(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.asset('assets/logo.png', width: 88, height: 88)),
                  const SizedBox(height: 20),
                  Text(S.welcome, textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 32),
                  point(Icons.forum, 'orange', S.sessions, S.welcomeHelp),
                  point(Icons.headphones, 'blue', S.sound, S.welcomeSound),
                  point(Icons.computer, 'gray', 'PC', S.welcomePc),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.qr_code_scanner), label: Text(S.addPc))),
          ),
        ]),
      ),
    );
  }
}
