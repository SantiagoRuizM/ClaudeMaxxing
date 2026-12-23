// How the connection with the PC looks: one line that is always in the same place (LinkLine), the card that says what
// happens and what to do once it is lost (LinkCard), and the sheet with the paired PCs (showPcSheet).
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'link.dart';
import 'logic.dart';
import 'strings.dart';
import 'ui.dart';

String linkLabel(PcLink link) => switch (link.phase) {
      LinkPhase.connecting => S.connecting,
      LinkPhase.online => link.back ? S.connectedAgain : S.connected,
      LinkPhase.reconnecting => S.reconnecting,
      LinkPhase.away when link.usesTailscale => S.tailscaleOff,
      LinkPhase.offline || LinkPhase.away => S.offline,
      LinkPhase.noNetwork => link.phone.net == PhoneNet.none ? S.noNetwork : S.noInternet,
      LinkPhase.off => S.off,
    };

Color linkColor(BuildContext context, PcLink link) => switch (link.phase) {
      LinkPhase.online => okColor(context),
      LinkPhase.reconnecting => warnColor(context),
      LinkPhase.connecting || LinkPhase.off => Theme.of(context).colorScheme.onSurfaceVariant,
      LinkPhase.offline || LinkPhase.noNetwork || LinkPhase.away => Theme.of(context).colorScheme.error,
    };

/// A dot that pulses while the connection is on its way.
class LinkDot extends StatefulWidget {
  const LinkDot({super.key, required this.link});

  final PcLink link;

  @override
  State<LinkDot> createState() => _LinkDotState();
}

class _LinkDotState extends State<LinkDot> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 800), lowerBound: 0.3, value: 1);

  @override
  void initState() {
    super.initState();
    widget.link.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(LinkDot old) {
    super.didUpdateWidget(old);
    if (old.link == widget.link) return;
    old.link.removeListener(_sync);
    widget.link.addListener(_sync);
    _sync();
  }

  void _sync() {
    final waiting = widget.link.phase == LinkPhase.connecting || widget.link.phase == LinkPhase.reconnecting;
    if (waiting && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!waiting) _pulse.value = 1;
  }

  @override
  void dispose() {
    widget.link.removeListener(_sync);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: FadeTransition(
          opacity: _pulse,
          child: ListenableBuilder(
            listenable: widget.link,
            builder: (context, _) => Container(width: 8, height: 8, decoration: BoxDecoration(color: linkColor(context, widget.link), shape: BoxShape.circle)),
          ),
        ),
      );
}

/// The PC's name and how the connection is; a tap opens the PCs.
class LinkLine extends StatelessWidget {
  const LinkLine({super.key, required this.link, required this.onTap});

  final PcLink link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          LinkDot(link: link),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(link.pc.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
          ListenableBuilder(
            listenable: link,
            builder: (context, _) => Semantics(
              liveRegion: true,
              child: Text(' · ${linkLabel(link)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: link.live && !link.back || link.phase == LinkPhase.connecting ? theme.colorScheme.onSurfaceVariant : linkColor(context, link))),
            ),
          ),
          Icon(Icons.keyboard_arrow_down, size: 17, color: theme.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

/// What happens and what to do, only while there is something to say: the connection lost, or the PC shutting down.
class LinkCard extends StatefulWidget {
  const LinkCard({super.key, required this.link, this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 18)});

  final PcLink link;
  final EdgeInsets margin;

  @override
  State<LinkCard> createState() => _LinkCardState();
}

class _LinkCardState extends State<LinkCard> {
  bool _trying = false;
  // The shutdown counts down here every second, between one answer of the PC and the next.
  Object? _seconds;
  DateTime _off = DateTime(0);
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int? _left(Object? seconds) {
    if (seconds != _seconds) {
      _seconds = seconds;
      _tick?.cancel();
      if (seconds is num) {
        _off = DateTime.now().add(Duration(seconds: seconds.toInt()));
        _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
      }
    }
    return seconds == null ? null : (_off.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, 3600);
  }

  Future<void> _retry() async {
    setState(() => _trying = true);
    await widget.link.retry();
    if (mounted) setState(() => _trying = false);
  }

  // The card stays until the PC says it is cancelled.
  Future<void> _cancelShutdown() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _trying = true);
    final done = await widget.link.act('power', 'shutdown-cancel');
    say(messenger, done.message);
    if (done.ok) await widget.link.poll();
    if (mounted) setState(() => _trying = false);
  }

  /// Where it is cut: the phone, Tailscale or the PC. What is behind a cut can't be known.
  Widget _checks(BuildContext context) {
    final link = widget.link;
    final phone = link.phone;
    final online = phone.net != PhoneNet.none && phone.internet;
    final looking = _trying || link.turning && phone.tailscale;
    return Column(children: [
      _check(context, S.yourPhone, online ? S.withInternet : phone.net == PhoneNet.none ? S.noNetwork : S.noInternet, ok: online),
      if (link.usesTailscale)
        _check(context, 'Tailscale', phone.tailscale ? S.turnedOn : link.turning ? S.turningOn : S.off, ok: phone.tailscale, busy: link.turning && !phone.tailscale),
      _check(context, link.pc.name, looking ? S.looking : link.phase == LinkPhase.offline ? S.silent : S.unchecked, ok: link.phase == LinkPhase.offline ? false : null, busy: looking),
    ]);
  }

  Widget _check(BuildContext context, String name, String how, {required bool? ok, bool busy = false}) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final color = busy || ok == null ? quiet : ok ? okColor(context) : theme.colorScheme.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: MergeSemantics(
        child: Row(children: [
          SizedBox.square(
            dimension: 18,
            child: busy
                ? const Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(ok == null ? Icons.remove_circle_outline : ok ? Icons.check_circle : Icons.cancel, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium)),
          Text(how, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.link,
        builder: (context, _) => AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _card(context) ?? const SizedBox(width: double.infinity),
        ),
      );

  Widget? _card(BuildContext context) {
    final link = widget.link;
    final pc = link.pc.name;
    final power = link.state?['power'] as Json?;
    final seconds = _left(!link.live ? null : power?['shutdown']);
    final seen = S.seen(link.lastSeen, DateTime.now());
    final tailscale = link.usesTailscale;
    final (IconData icon, String title, String help) = switch (link.phase) {
      _ when link.turning && !link.live => link.phone.tailscale ? (Icons.vpn_lock, S.tailscaleIsOn, S.lookingFor(pc)) : (Icons.vpn_lock, S.tailscaleTurning, S.tailscaleTurningHelp),
      LinkPhase.offline => (Icons.cloud_off_outlined, S.offlineTitle(pc), tailscale ? S.offlinePcHelp(seen) : S.offlineHelp(seen)),
      LinkPhase.noNetwork => link.phone.net == PhoneNet.none ? (Icons.wifi_off, S.noNetworkTitle, S.noNetworkHelp(pc)) : (Icons.wifi_off, S.noInternetTitle, S.noInternetHelp(pc)),
      LinkPhase.away when tailscale && link.tailscaleFailed => (Icons.vpn_lock, S.tailscaleFailed, S.tailscaleFailedHelp),
      LinkPhase.away when tailscale => (Icons.vpn_lock, S.tailscaleOffTitle, S.tailscaleOffHelp(pc)),
      LinkPhase.away => (Icons.signal_cellular_alt, S.awayTitle, S.awayHelpWifi(pc)),
      LinkPhase.off => (Icons.power_settings_new, S.offTitle(pc), S.offHelp),
      LinkPhase.online when seconds != null => (Icons.power_settings_new, S.shutdownIn(pc, seconds), S.shutdownHelp),
      _ => (Icons.check, '', ''),
    };
    if (title.isEmpty) return null;
    final theme = Theme.of(context);
    final busy = _trying || link.turning;
    Widget label(String text) => busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(text);
    return Container(
      width: double.infinity,
      margin: widget.margin,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 26, color: link.live ? warnColor(context) : linkColor(context, link)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 3),
            Text(help, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
            if (!link.live && link.phase != LinkPhase.off) ...[const SizedBox(height: 10), _checks(context)],
            const SizedBox(height: 12),
            if (link.live)
              FilledButton(onPressed: busy ? null : _cancelShutdown, child: label(S.cancelShutdown))
            else if (link.phase == LinkPhase.away && tailscale && link.tailscaleFailed)
              FilledButton(onPressed: PcLink.openTailscale, child: Text(S.openTailscale))
            else if (link.phase == LinkPhase.away && tailscale)
              FilledButton(onPressed: busy ? null : link.turnOnTailscale, child: label(S.turnOnTailscale))
            else
              FilledButton(onPressed: busy ? null : _retry, child: label(S.retry)),
          ]),
        ),
      ]),
    );
  }
}

/// The paired PCs and what can be done with them (main.dart keeps the list).
class PcChoice {
  const PcChoice({required this.pcs, required this.onPick, required this.onAdd, required this.onForget});

  final List<Pc> pcs;
  final ValueChanged<Pc> onPick;
  final VoidCallback onAdd;
  final ValueChanged<Pc> onForget;
}

String routeLabel(String? host) {
  if (host == null) return '';
  return isTailscale(host) ? 'Tailscale' : S.sameNetwork;
}

Future<void> showPcSheet(BuildContext context, PcLink link, PcChoice choice) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        void close(VoidCallback then) {
          Navigator.pop(context);
          then();
        }

        return onSheet(
          context,
          S.myPcs,
          ListenableBuilder(
            listenable: link,
            builder: (context, _) => Column(children: [
              Group(children: [
                for (final pc in choice.pcs)
                  Cell(
                    title: pc.name,
                    leading: const Icon(Icons.computer, size: 22),
                    trailing: pc == link.pc ? Icon(Icons.check, color: theme.colorScheme.primary, size: 22) : null,
                    onTap: () => close(() {
                      if (pc != link.pc) choice.onPick(pc);
                    }),
                  ),
                Cell(title: S.addPc, leading: Icon(Icons.qr_code_scanner, size: 22, color: theme.colorScheme.primary), color: theme.colorScheme.primary, onTap: () => close(choice.onAdd)),
              ]),
              Group(header: link.pc.name, children: [
                Cell(title: S.status, value: linkLabel(link)),
                if (link.pc.lastHost != null) Cell(title: S.route, value: '${routeLabel(link.pc.lastHost)}\n${link.pc.lastHost}'),
                if (link.lastSeen != null && !link.live) Cell(title: S.lastSeen, value: S.ago(DateTime.now().difference(link.lastSeen!))),
                if (!link.live) Cell(title: S.retry, color: theme.colorScheme.primary, onTap: link.retry),
                Cell(
                  title: S.forget,
                  color: theme.colorScheme.error,
                  onTap: () async {
                    if (!await confirm(context, S.forgetAsk(link.pc.name), yes: S.forget, no: S.cancel, danger: true) || !context.mounted) return;
                    close(() => choice.onForget(link.pc));
                  },
                ),
              ]),
            ]),
          ),
        );
      },
    );
