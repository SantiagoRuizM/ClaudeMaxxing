// The PC tab: what is done to the PC in one tap (its windows, its screen, the shutdown), then ClaudeMaxxing's sections in
// groups. The PC says which sections it has (lib\mobile.ps1); where each one goes and its icon are chosen here, and one
// this app does not know lands in Trabajo.
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'chat.dart';
import 'eggs.dart';
import 'files.dart';
import 'items.dart';
import 'link.dart';
import 'link_view.dart';
import 'strings.dart';
import 'tab_page.dart';
import 'ui.dart';

const _places = <String, (String group, IconData icon, String tint)>{
  'usage': ('plan', Icons.data_usage, 'orange'),
  'plan': ('plan', Icons.event_note, 'orange'),
  'stats': ('plan', Icons.bar_chart, 'blue'),
  'code': ('work', Icons.terminal, 'gray'),
  'envs': ('work', Icons.layers, 'teal'),
  'skills': ('work', Icons.extension, 'purple'),
  'whip': ('work', Icons.bolt, 'orange'),
  'anthropic': ('work', Icons.auto_awesome, 'indigo'),
  'business': ('work', Icons.business_center, 'blue'),
  'screen': ('devices', Icons.desktop_windows, 'blue'),
  'power': ('devices', Icons.power_settings_new, 'gray'),
  'pcs': ('devices', Icons.devices, 'green'),
  'mobile': ('devices', Icons.smartphone, 'indigo'),
  'settings': ('settings', Icons.settings, 'gray'),
  'music': ('sound', Icons.library_music, 'pink'),
  'voice': ('sound', Icons.record_voice_over, 'purple'),
  'whisper': ('sound', Icons.hearing, 'teal'),
  // The app draws these itself.
  'home': ('', Icons.home, 'gray'),
  'sound': ('', Icons.volume_up, 'pink'),
};

/// The PC's sections of a [group], in the order of the map above; the unknown ones at the end of 'work'.
List<({String id, String label})> sectionsIn(PcLink link, String group) {
  final all = [for (final s in (link.state?['sections'] as List? ?? const []).cast<Json>()) (id: '${s['id']}', label: '${s['label']}')];
  // A PC that says how its screen and the shutdown are has the big buttons for both.
  final buttons = link.state?['power'] != null;
  final order = _places.keys.toList();
  int place(String id) => order.contains(id) ? order.indexOf(id) : order.length;
  return [
    for (final s in all)
      if ((_places[s.id]?.$1 ?? 'work') == group && !(buttons && (s.id == 'power' || s.id == 'screen'))) s,
  ]..sort((a, b) => place(a.id).compareTo(place(b.id)));
}

void openSection(BuildContext context, PcLink link, String id, String label) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SectionScreen(link: link, id: id, title: label)));

/// The row that opens a section.
class SectionCell extends StatelessWidget {
  const SectionCell({super.key, required this.link, required this.id, required this.label});

  final PcLink link;
  final String id;
  final String label;

  @override
  Widget build(BuildContext context) => Cell(
        leading: TileIcon(_places[id]?.$2 ?? Icons.widgets_outlined, _places[id]?.$3 ?? 'gray'),
        title: label,
        chevron: true,
        onTap: () => openSection(context, link, id, label),
      );
}

class PcTab extends StatelessWidget {
  const PcTab({super.key, required this.link, required this.header});

  final PcLink link;
  final Widget header;

  Future<void> _end(BuildContext context, String id) async {
    final messenger = ScaffoldMessenger.of(context);
    say(messenger, (await link.act('power', id)).message);
  }

  @override
  Widget build(BuildContext context) => TabPage(link: link, header: header, children: [
        ListenableBuilder(
          listenable: link,
          builder: (context, _) {
            final account = link.state?['account'] as Json?;
            final ends = (link.state?['endItems'] as List? ?? const []).cast<Json>();
            Widget group(String title, String group, {List<Widget> first = const [], List<Widget> last = const []}) {
              final rows = [...first, for (final s in sectionsIn(link, group)) SectionCell(link: link, id: s.id, label: s.label), ...last];
              return rows.isEmpty ? const SizedBox.shrink() : Group(header: title, inset: 60, children: rows);
            }

            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (link.state?['power'] != null) _Buttons(link: link),
              group(S.groupPlan, 'plan', first: [
                if (account != null) Cell(leading: const TileIcon(Icons.person, 'gray'), title: '${account['title']}', subtitle: '${account['detail']}'),
              ]),
              group(S.groupWork, 'work'),
              group(S.groupDevices, 'devices'),
              group(S.groupSettings, 'settings', last: [
                Cell(
                  leading: const TileIcon(Icons.palette, 'pink'),
                  title: S.chatStyle,
                  chevron: true,
                  onTap: () => showChatStyleSheet(context, Theme.of(context).colorScheme.primary),
                ),
              ]),
              // Last and in red: close every session, sign Claude out on the PC (registered under power, lib\mobile.ps1).
              if (ends.isNotEmpty) ItemsView(items: ends, live: link.live, onAction: (id, _) => _end(context, id)),
            ]);
          },
        ),
      ]);
}

/// The PC's windows, its screen dark or lit and the shutdown: three big buttons, as in the phone's own controls.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.link});

  final PcLink link;

  Future<void> _act(BuildContext context, String id, Json change) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await link.act('power', id, part: 'power', change: change);
    if (!done.ok) say(messenger, done.message);
  }

  Future<void> _shutDown(BuildContext context) async {
    if (await confirm(context, S.shutDownAsk(link.pc.name), yes: S.shutDown, no: S.cancel, danger: true) && context.mounted) {
      await _act(context, 'shutdown', {'shutdown': 60});
    }
  }

  @override
  Widget build(BuildContext context) {
    final power = link.state!['power'] as Json;
    final dark = power['dark'] == true;
    final windows = (link.state?['sections'] as List? ?? const []).cast<Json>().where((s) => s['id'] == 'screen').firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
      child: Row(children: [
        if (windows != null) ...[
          _BigButton(icon: Icons.desktop_windows_outlined, label: S.windows, onTap: () => openSection(context, link, 'screen', '${windows['label']}')),
          const SizedBox(width: 10),
        ],
        _BigButton(
          icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          label: dark ? S.lighten : S.darken,
          on: dark,
          onTap: link.live ? () => _act(context, dark ? 'dark-off' : 'dark-on', {'dark': !dark}) : null,
        ),
        const SizedBox(width: 10),
        _BigButton(
          icon: Icons.power_settings_new,
          label: S.shutDown,
          danger: true,
          // Under way, the card on top counts down and cancels it.
          onTap: link.live && power['shutdown'] == null ? () => _shutDown(context) : null,
        ),
      ]),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label, required this.onTap, this.on = false, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = on ? scheme.onPrimary : danger ? scheme.error : scheme.onSurface;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: Material(
          color: on ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Opacity(
              opacity: onTap == null ? 0.45 : 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 84),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, size: 26, color: fg),
                    const SizedBox(height: 7),
                    Text(label, textAlign: TextAlign.center, maxLines: 2, style: theme.textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One section, drawn at once with what it had the last time and refreshed every 5 seconds while it is open.
class SectionScreen extends StatefulWidget {
  const SectionScreen({super.key, required this.link, required this.id, required this.title});

  final PcLink link;
  final String id;
  final String title;

  @override
  State<SectionScreen> createState() => _SectionScreenState();
}

class _SectionScreenState extends State<SectionScreen> {
  late List<Json>? _items = widget.link.sections[widget.id];
  String _error = '';
  int _acting = 0;
  int _acts = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_acting == 0 && widget.link.live && widget.link.foreground) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _show(Object? section) {
    final items = ((section as Map?)?['items'] as List? ?? const []).cast<Json>();
    widget.link.sections[widget.id] = items;
    if (!mounted) return;
    setState(() {
      _items = items;
      _error = '';
    });
  }

  Future<void> _load() async {
    final acts = _acts;
    try {
      final section = await widget.link.api.section(widget.id);
      // What it said before something was touched is old.
      if (acts == _acts) _show(section);
    } on ApiError catch (e) {
      // Unreachable: the connection's card says it.
      if (mounted && e.status != 0) setState(() => _error = e.message);
    }
  }

  Future<void> _act(String id, int? arg) async {
    final messenger = ScaffoldMessenger.of(context);
    final before = _items;
    setState(() {
      _acts++;
      _acting++;
      // A switch moves with the finger; the PC's answer says how it ended.
      _items = [for (final i in _items ?? const <Json>[]) i['id'] == id && i['t'] == 'switch' ? {...i, 'on': i['on'] != true} : i];
    });
    try {
      final answer = await widget.link.api.action(widget.id, id, arg);
      _show(answer['section']);
      say(messenger, '${answer['message'] ?? ''}');
      unawaited(widget.link.poll());
    } on ApiError catch (e) {
      if (mounted) setState(() => _items = before);
      say(messenger, e.status == 0 ? S.noAnswer : e.message);
    } finally {
      if (mounted) setState(() => _acting--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    final theme = Theme.of(context);
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        bottom: _acting > 0 ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListenableBuilder(
          listenable: link,
          builder: (context, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: EdgeInsets.only(top: 10, bottom: MediaQuery.paddingOf(context).bottom),
            children: [
              LinkCard(link: link),
              if (_error.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(32, 0, 32, 16), child: Text(_error, style: TextStyle(color: theme.colorScheme.error))),
              if (items == null)
                link.live && _error.isEmpty ? const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())) : const SizedBox.shrink()
              else if (items.isEmpty)
                Padding(padding: const EdgeInsets.all(48), child: Text(S.nothingHere, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)))
              else
                ItemsView(
                  items: items,
                  onAction: _act,
                  busy: _acting > 0,
                  live: link.live,
                  onOpenFile: (f) => openPcFile(context, link.api, '${f['id']}', '${f['name']}', '${f['mime']}'),
                  optionPreview: (symbol, color) => Row(mainAxisSize: MainAxisSize.min, children: [
                    Egg(api: link.api, color: color, symbol: symbol, state: 'idle'),
                    const SizedBox(width: 4),
                    Egg(api: link.api, color: color, symbol: symbol, state: 'thinking'),
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
