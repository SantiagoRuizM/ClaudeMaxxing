// The Sound tab: what plays on the PC with its controls, listening to it on the phone, what the phone does when an agent
// finishes, and the voice. Also the bar over the tabs (SoundBar) that keeps what plays, or the call, one tap away.
import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'call.dart';
import 'dictate.dart';
import 'link.dart';
import 'listen.dart';
import 'notify.dart';
import 'pc_tab.dart';
import 'session.dart';
import 'store.dart';
import 'strings.dart';
import 'tab_page.dart';
import 'ui.dart';
import 'voices.dart';

/// When an agent speaks on the PC: 'off', 'ring' (call me) or 'speak' (play its voice note right away).
final alertMode = ValueNotifier('off');
const _alertKey = 'ringOnSpeech';

Future<void> loadAlertMode() async {
  final v = await readSetting(_alertKey);
  alertMode.value = v == 'true' ? 'ring' : v == 'speak' ? 'speak' : 'off'; // 'true': before 'speak'
}

Future<void> setAlertMode(String mode) async {
  if (mode == alertMode.value) return;
  alertMode.value = mode;
  await writeSetting(_alertKey, mode == 'ring' ? 'true' : mode);
  if (mode == 'ring') await SessionNotification.instance.requestPermission();
  if (mode != 'speak') await VoicePlayer.instance.stop();
}

/// Escuchar aquí: on until turned off or the PC goes away.
Future<void> toggleListen(ScaffoldMessengerState messenger, PcLink link) async {
  if (PcListener.instance.active) return PcListener.instance.stop();
  try {
    await PcListener.instance.start(link.api);
  } on Object catch (e) {
    say(messenger, '${S.listenEnded} $e');
  }
}

Future<void> pressMedia(BuildContext context, PcLink link, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  unawaited(HapticFeedback.lightImpact());
  final playing = link.sound?['playing'] == true;
  final done = await link.act('sound', id, part: 'sound', change: id == 'media-play' ? {'playing': !playing} : const {});
  if (!done.ok) say(messenger, done.message);
}

String songOf(PcLink link) => '${link.sound?['title'] ?? ''}';
String bandOf(PcLink link) => ['${link.sound?['artist'] ?? ''}', '${link.sound?['app'] ?? ''}'].where((p) => p.isNotEmpty).join(' · ');

class SoundTab extends StatelessWidget {
  const SoundTab({super.key, required this.link, required this.header});

  final PcLink link;
  final Widget header;

  @override
  Widget build(BuildContext context) => TabPage(
        link: link,
        header: header,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([link, PcListener.instance]),
            builder: (context, _) {
              final sound = link.sound;
              return Column(children: [
                if (sound != null) _NowPlaying(link: link),
                Group(inset: 60, footer: S.listenNote, children: [
                  _listenCell(context),
                  if (Theme.of(context).platform == TargetPlatform.android)
                    ValueListenableBuilder<bool>(
                      valueListenable: Dictation.instance.whatsAppGesture,
                      builder: (context, on, _) => SwitchCell(
                        leading: const TileIcon(Icons.chat_outlined, 'green'),
                        title: S.whatsAppGesture,
                        subtitle: on ? S.whatsAppGestureOn : S.whatsAppGestureOff,
                        on: on,
                        onChanged: Dictation.instance.setWhatsAppGesture,
                      ),
                    ),
                  if (sound != null)
                    SwitchCell(
                      leading: const TileIcon(Icons.volume_off, 'gray'),
                      title: S.mutePc,
                      subtitle: sound['muted'] == true ? S.mutePcOn : S.mutePcOff,
                      on: sound['muted'] == true,
                      onChanged: link.live ? (on) => _mute(context, on) : null,
                    )
                  // A PC from before the player: its own section.
                  else if (link.state != null)
                    SectionCell(link: link, id: 'sound', label: S.pcSound),
                ]),
              ]);
            },
          ),
          ValueListenableBuilder<String>(
            valueListenable: alertMode,
            builder: (context, mode, _) => Group(
              header: S.whenSpeaks,
              footer: switch (mode) { 'ring' => S.alertRingHelp, 'speak' => S.alertSpeakHelp, _ => S.alertOffHelp },
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Segmented(value: mode, onChanged: setAlertMode, options: {'off': S.alertOff, 'ring': S.alertRing, 'speak': S.alertSpeak}),
                ),
              ],
            ),
          ),
          ListenableBuilder(
            listenable: link,
            builder: (context, _) => Group(header: S.voices, inset: 60, children: [
              ValueListenableBuilder<List<VoiceNote>>(
                valueListenable: VoiceStore.instance.notes,
                builder: (context, notes, _) => Cell(
                  leading: const TileIcon(Icons.graphic_eq, 'orange'),
                  title: S.voiceNotes,
                  value: notes.isEmpty ? '' : '${notes.length}',
                  chevron: true,
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => VoiceNotesPage(sessionColor: Theme.of(context).colorScheme.primary))),
                ),
              ),
              for (final s in sectionsIn(link, 'sound')) SectionCell(link: link, id: s.id, label: s.label),
            ]),
          ),
        ],
      );

  Widget _listenCell(BuildContext context) {
    final listener = PcListener.instance;
    return SwitchCell(
      leading: const TileIcon(Icons.headphones, 'blue'),
      title: S.listenHere,
      subtitle: !listener.active
          ? S.listenHereOff
          : listener.reconnecting
              ? S.reconnecting
              : listener.compressed
                  ? S.listenLiveData
                  : S.listenLive,
      on: listener.active,
      onChanged: link.live || listener.active ? (_) => toggleListen(ScaffoldMessenger.of(context), link) : null,
    );
  }

  Future<void> _mute(BuildContext context, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await link.act('sound', 'pc-mute', part: 'sound', change: {'muted': on});
    if (!done.ok) say(messenger, done.message);
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.link});

  final PcLink link;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final song = songOf(link);
    final empty = song.isEmpty;
    final band = empty ? S.nothingPlayingHelp : bandOf(link);
    final playing = !empty && link.sound?['playing'] == true;
    VoidCallback? press(String id) => link.live ? () => pressMedia(context, link, id) : null;
    return Group(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(children: [
          Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
              child: Icon(empty ? Icons.music_off_outlined : Icons.music_note, size: 28, color: empty ? muted : theme.colorScheme.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(empty ? S.nothingPlaying : song, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                if (band.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(band, style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.3))),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: S.previous, iconSize: 34, onPressed: empty ? null : press('media-prev'), icon: const Icon(Icons.fast_rewind_rounded)),
            const SizedBox(width: 26),
            IconButton.filled(
              tooltip: playing ? S.pause : S.play,
              iconSize: 36,
              style: IconButton.styleFrom(fixedSize: const Size(64, 64)),
              onPressed: press('media-play'),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(playing)),
              ),
            ),
            const SizedBox(width: 26),
            IconButton(tooltip: S.next, iconSize: 34, onPressed: empty ? null : press('media-next'), icon: const Icon(Icons.fast_forward_rounded)),
          ]),
        ]),
      ),
    ]);
  }
}

/// One choice of a few, all in sight.
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.value, required this.options, required this.onChanged});

  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CupertinoSlidingSegmentedControl<String>(
      groupValue: value,
      backgroundColor: theme.colorScheme.surfaceContainerHigh,
      thumbColor: theme.brightness == Brightness.dark ? const Color(0xFF636366) : Colors.white,
      onValueChanged: (v) {
        if (v != null) onChanged(v);
      },
      children: {
        for (final MapEntry(:key, value: label) in options.entries)
          key: Semantics(
            selected: key == value,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: Text(label, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: key == value ? FontWeight.w600 : FontWeight.w400)),
            ),
          ),
      },
    );
  }
}

/// Over the tabs, only with something to say: the call under way, the PC heard here, or the song on it.
class SoundBar extends StatelessWidget {
  const SoundBar({super.key, required this.link, required this.onOpen, required this.onSoundTab});

  final PcLink link;
  final VoidCallback onOpen;
  final bool onSoundTab;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([link, PcListener.instance, Call.instance]),
        builder: (context, _) => AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _bar(context) ?? const SizedBox(width: double.infinity),
        ),
      );

  Widget? _bar(BuildContext context) {
    final call = Call.instance;
    if (call.active) {
      final session = link.sessions.where((s) => '${s['id']}' == call.session).firstOrNull;
      return _row(context,
          leading: Icon(Icons.phone_in_talk, color: okColor(context), size: 22),
          title: S.callWith(call.name),
          sub: call.statusText,
          onTap: () => openCall(context, link, session ?? {'id': call.session, 'name': call.name}));
    }
    if (onSoundTab) return null;
    final listener = PcListener.instance;
    final song = songOf(link);
    final playing = song.isNotEmpty && link.sound?['playing'] == true;
    if (!listener.active && !(playing && link.live)) return null;
    return _row(
      context,
      leading: Icon(listener.active ? Icons.headphones : Icons.music_note, color: Theme.of(context).colorScheme.primary, size: 22),
      title: song.isEmpty ? S.listeningTo(link.pc.name) : song,
      sub: !listener.active
          ? bandOf(link)
          : listener.reconnecting
              ? S.reconnecting
              : song.isEmpty
                  ? S.listenLive
                  : S.listeningTo(link.pc.name),
      onTap: onOpen,
      actions: [
        if (song.isNotEmpty)
          IconButton(
            tooltip: playing ? S.pause : S.play,
            onPressed: link.live ? () => pressMedia(context, link, 'media-play') : null,
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28),
          ),
        if (listener.active) IconButton(tooltip: S.stopListening, onPressed: listener.stop, icon: const Icon(Icons.close, size: 22)),
      ],
    );
  }

  Widget _row(BuildContext context, {required Widget leading, required String title, required String sub, required VoidCallback onTap, List<Widget> actions = const []}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Material(
        color: theme.brightness == Brightness.dark ? theme.colorScheme.surfaceContainerHigh : theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
              child: Row(children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                    if (sub.isNotEmpty)
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]),
                ),
                ...actions,
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
