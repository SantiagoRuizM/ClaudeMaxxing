// The Sessions tab: every session open on the PC, a new one, and the plan at a glance.
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'eggs.dart';
import 'items.dart';
import 'link.dart';
import 'pc_tab.dart';
import 'session.dart';
import 'strings.dart';
import 'tab_page.dart';
import 'ui.dart';
import 'update.dart';

class SessionsTab extends StatelessWidget {
  const SessionsTab({super.key, required this.link, required this.header});

  final PcLink link;
  final Widget header;

  @override
  Widget build(BuildContext context) => TabPage(link: link, header: header, children: [
        const _UpdateCard(),
        ListenableBuilder(
          listenable: link,
          builder: (context, _) {
            final sessions = link.sessions;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (link.state == null)
                link.lost ? const SizedBox.shrink() : const _Loading()
              else if (sessions.isEmpty)
                _NoSessions(link: link)
              else
                Group(inset: 70, children: [for (final s in sessions) _SessionCell(key: ValueKey(s['id']), link: link, session: s)]),
              if (link.state?['plan'] != null) _Plan(link: link),
            ]);
          },
        ),
      ]);
}

class _SessionCell extends StatelessWidget {
  const _SessionCell({super.key, required this.link, required this.session});

  final PcLink link;
  final Json session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final state = '${session['state']}';
    final waits = link.unseen.contains('${session['id']}');
    final small = theme.textTheme.bodyMedium?.copyWith(color: muted, height: 1.3);
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionScreen(link: link, id: '${session['id']}'))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(children: [
          Egg(api: link.api, color: '${session['color']}', state: link.live ? state : 'idle', size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${session['name']}', style: theme.textTheme.titleMedium),
                  if ('${session['role']}'.isNotEmpty) TextSpan(text: '  ${session['role']}', style: small),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(style: small, children: [
                  if (waits)
                    TextSpan(text: S.waiting, style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600))
                  // Lost, what it was doing is no news.
                  else if (!link.lost)
                    TextSpan(text: stateLabel(state), style: state == 'idle' ? null : TextStyle(color: theme.colorScheme.onSurface)),
                  TextSpan(text: waits || !link.lost ? ' · ${session['folder']}' : '${session['folder']}'),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          if (waits)
            Container(width: 10, height: 10, margin: const EdgeInsets.only(left: 8), decoration: BoxDecoration(color: theme.colorScheme.primary, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right, size: 20, color: muted.withOpacity(0.7)),
        ]),
      ),
    );
  }
}

/// The two limits of the plan at a glance; a tap opens Uso y agenda.
class _Plan extends StatelessWidget {
  const _Plan({required this.link});

  final PcLink link;

  @override
  Widget build(BuildContext context) {
    final plan = link.state!['plan'] as Json;
    final usage = (link.state?['sections'] as List? ?? const []).cast<Json>().where((s) => s['id'] == 'usage').firstOrNull;
    Widget meter(String label, Object? window) {
      final w = window as Map?;
      return Expanded(child: Meter(label: label, percent: w?['percent'] as num?, sub: '${w?['reset'] ?? ''}'));
    }

    return Group(header: S.groupPlan, children: [
      InkWell(
        onTap: usage == null ? null : () => openSection(context, link, 'usage', '${usage['label']}'),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [meter(S.session5h, plan['session']), meter(S.week, plan['weekly'])]),
      ),
    ]);
  }
}

class _NoSessions extends StatelessWidget {
  const _NoSessions({required this.link});

  final PcLink link;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 40, 40, 56),
      child: Column(children: [
        Icon(Icons.forum_outlined, size: 52, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 14),
        Text(S.noSessions, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(S.noSessionsHelp, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
        const SizedBox(height: 20),
        if (link.state?['newSession'] != null)
          FilledButton.icon(onPressed: link.live ? () => newSession(context, link) : null, icon: const Icon(Icons.add), label: Text(S.newSession)),
      ]),
    );
  }
}

/// The shape of the list while the first answer is on its way (only the first time: later it opens with the last one).
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    Widget bar(double width, double height) =>
        Container(width: width, height: height, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2)));
    return ExcludeSemantics(
      child: Group(inset: 70, children: [
        for (final width in [150.0, 110.0, 130.0])
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
            child: Row(children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12))),
              const SizedBox(width: 14),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(width, 14), const SizedBox(height: 9), bar(width + 50, 11)]),
            ]),
          ),
      ]),
    );
  }
}

class NewSessionButton extends StatelessWidget {
  const NewSessionButton({super.key, required this.link});

  final PcLink link;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) => link.state?['newSession'] == null
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: S.newSession,
                onPressed: link.live ? () => newSession(context, link) : null,
                icon: const Icon(Icons.add, size: 28),
                color: Theme.of(context).colorScheme.primary,
              ),
      );
}

/// A new Claude Code session in one of the PC's recent folders, two taps. The item is Claude Code's Nueva sesión
/// (lib\mobile.ps1): its step is the folder's place in the options.
Future<void> newSession(BuildContext context, PcLink link) async {
  final item = link.state!['newSession'] as Json;
  final options = (item['options'] as List).cast<Json>();
  final messenger = ScaffoldMessenger.of(context);
  final step = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: onSheet(
        context,
        S.pickFolder,
        Group(inset: 52, children: [
          for (final (i, o) in options.indexed)
            if ('${o['k']}'.isNotEmpty)
              Cell(leading: const Icon(Icons.folder_outlined, size: 22), title: '${o['label']}', subtitle: '${o['k']}', onTap: () => Navigator.pop(context, i)),
        ]),
      ),
    ),
  );
  if (step == null) return;
  try {
    final answer = await link.api.action('code', '${item['id']}', step);
    say(messenger, '${answer['message'] ?? ''}');
    unawaited(link.poll());
  } on ApiError catch (e) {
    say(messenger, e.status == 0 ? S.noAnswer : e.message);
  }
}

/// A newer version of the app: a card on top until it is downloaded or put off.
class _UpdateCard extends StatelessWidget {
  const _UpdateCard();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: appUpdate,
        builder: (context, version, _) => version == null
            ? const SizedBox.shrink()
            : Group(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(right: 8), child: Text(S.updateAvailable(version), style: Theme.of(context).textTheme.bodyMedium)),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton(onPressed: () => appUpdate.value = null, child: Text(S.updateLater)),
                      TextButton(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          if (await downloadUpdate()) {
                            appUpdate.value = null;
                          } else {
                            say(messenger, S.updateFailed);
                          }
                        },
                        child: Text(S.updateDownload, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ]),
                ),
              ]),
      );
}
