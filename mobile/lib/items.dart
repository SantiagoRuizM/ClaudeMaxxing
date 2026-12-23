// Draws a section the PC described (lib\mobile.ps1: text, caption, row, file, meter, switch, button, choice, stepper).
// Every action goes back to the PC by the item's id; the PC answers with the section as it is now.
import 'package:flutter/material.dart';

import 'chat.dart';
import 'logic.dart';
import 'strings.dart';
import 'ui.dart';

typedef OnAction = Future<void> Function(String id, int? arg);

/// The pictures before an option's name, for a choice with 'preview' (the color to draw them in).
typedef OptionPreview = Widget Function(String key, String color);

Color? hexColor(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(int.parse(hex.substring(1), radix: 16) | 0xFF000000);
}

Color toneColor(BuildContext context, String? tone) {
  final scheme = Theme.of(context).colorScheme;
  switch (tone) {
    case 'ok':
      return okColor(context);
    case 'warn':
      return warnColor(context);
    case 'error':
      return scheme.error;
    case 'muted' || 'faint':
      return scheme.onSurfaceVariant;
    default:
      return scheme.onSurface;
  }
}

class ItemsView extends StatelessWidget {
  const ItemsView({super.key, required this.items, required this.onAction, this.busy = false, this.live = true, this.optionPreview, this.onOpenFile});

  final List<Map<String, dynamic>> items;
  final OptionPreview? optionPreview;
  final OnAction onAction;
  final OnOpenFile? onOpenFile;
  final bool busy;

  /// The PC answers: without it everything can be read and nothing touched.
  final bool live;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final g in itemGroups(items)) _group(context, g)]);

  Widget _group(BuildContext context, ItemGroup g) => Group(
        header: g.header,
        headerRight: g.right,
        footer: g.notes.join('\n'),
        children: [for (final item in g.rows) _item(context, item)],
      );

  // An item with 'confirm' (shut down the PC, switch environment) asks here first: nobody may be at the PC to answer.
  Future<void> _run(BuildContext context, Map<String, dynamic> item, int? arg) async {
    final ask = '${item['confirm'] ?? ''}';
    if (ask.isNotEmpty && !await confirm(context, ask, yes: S.yes, no: S.cancel, danger: item['danger'] == true)) return;
    await onAction('${item['id'] ?? ''}', arg);
  }

  Widget _item(BuildContext context, Map<String, dynamic> item) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurfaceVariant;
    final enabled = item['enabled'] != false && live;
    final label = '${item['label'] ?? ''}';
    final sub = '${item['sub'] ?? ''}';
    switch (item['t']) {
      case 'text':
        return Cell(title: '${item['text']}', color: toneColor(context, item['tone'] as String?));
      case 'row':
        final dot = hexColor(item['color'] as String?);
        return Cell(
          title: label,
          color: toneColor(context, item['tone'] as String?),
          subtitle: sub,
          value: '${item['right'] ?? ''}',
          leading: dot == null ? null : CircleAvatar(radius: 6, backgroundColor: dot),
        );
      // A file the PC offers (a window of Pantalla): a tap opens it in the viewer, which can refresh it.
      case 'file':
        return Cell(
          title: '${item['name']}',
          subtitle: sub,
          leading: Icon(attachmentIcon('${item['name']}.${'${item['mime']}'.split('/').last}'), color: accent, size: 22),
          enabled: onOpenFile != null && live,
          chevron: true,
          onTap: () => onOpenFile?.call(item),
        );
      case 'meter':
        return Meter(label: label, percent: item['percent'] as num?, sub: sub);
      case 'switch':
        return SwitchCell(title: label, subtitle: sub, on: item['on'] == true, onChanged: enabled ? (_) => _run(context, item, null) : null);
      case 'button':
        return Cell(
          title: label,
          color: item['danger'] == true ? theme.colorScheme.error : accent,
          enabled: enabled,
          onTap: () => _run(context, item, null),
          // The computer says it happens on the PC.
          trailing: item['pc'] == true ? Icon(Icons.computer, size: 19, color: muted) : null,
        );
      case 'choice':
        final options = (item['options'] as List).cast<Map<String, dynamic>>();
        final keys = options.map((o) => '${o['k']}').toList();
        final current = '${item['current'] ?? ''}';
        final absolute = item['absolute'] == true;
        final previewColor = item['preview'] as String?;
        final preview = previewColor == null ? null : optionPreview;
        return Cell(
          title: label,
          enabled: enabled,
          trailing: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: keys.contains(current) ? current : null,
              isDense: true,
              borderRadius: BorderRadius.circular(14),
              dropdownColor: theme.colorScheme.surfaceContainerHigh,
              icon: Icon(Icons.unfold_more, size: 18, color: muted),
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              hint: absolute ? Text('${options.first['label']}') : null,
              // Its step counts from the option on: not while the PC is changing it.
              onChanged: enabled && !busy
                  ? (k) {
                      if (k == null || k == current) return;
                      _run(context, item, choiceStep(keys, current, k, absolute: absolute));
                    }
                  : null,
              items: [
                for (final o in options)
                  if (!(absolute && '${o['k']}'.isEmpty))
                    DropdownMenuItem(
                      value: '${o['k']}',
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (preview != null) ...[preview('${o['k']}', previewColor!), const SizedBox(width: 8)],
                        ConstrainedBox(constraints: BoxConstraints(maxWidth: preview == null ? 150 : 80), child: Text('${o['label']}', overflow: TextOverflow.ellipsis)),
                      ]),
                    ),
              ],
            ),
          ),
        );
      case 'stepper':
        return Cell(
          title: label,
          enabled: enabled,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: enabled ? () => _run(context, item, -1) : null, icon: Icon(Icons.remove_circle_outline, color: accent)),
            Text('${item['value']}', style: theme.textTheme.titleMedium),
            IconButton(onPressed: enabled ? () => _run(context, item, 1) : null, icon: Icon(Icons.add_circle_outline, color: accent)),
          ]),
        );
    }
    return const SizedBox.shrink();
  }
}

/// How much of a limit of the plan is used, and when it starts again.
class Meter extends StatelessWidget {
  const Meter({super.key, required this.label, required this.percent, required this.sub});

  final String label;
  final num? percent;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = percent;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(p == null ? '–' : '$p %', style: theme.textTheme.titleMedium),
        ]),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: p == null ? 0 : (p / 100).clamp(0, 1).toDouble(),
            minHeight: 6,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            color: p != null && p >= 90 ? warnColor(context) : null,
          ),
        ),
        if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: muted))),
      ]),
    );
  }
}
