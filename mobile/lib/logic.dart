// The pure parts of the app, tested in test\logic_test.dart.

/// Where the session on screen is in [after]: itself, or after a /clear, which gives its window a new conversation, the
/// one in the same window ([slot]). -1 when it closed.
int sessionPlace(String id, Object? slot, List<Map<String, dynamic>> after) {
  final i = after.indexWhere((s) => '${s['id']}' == id);
  return i >= 0 || slot == null ? i : after.indexWhere((s) => s['slot'] == slot);
}

/// How the link with the PC is. noNetwork, away and off are offline with a known reason: the phone has no network or no
/// internet, it has no way to the PC (Tailscale off, or only mobile data), or the shutdown asked from the app.
enum LinkPhase { connecting, online, reconnecting, offline, noNetwork, away, off }

/// The phone's network, as MainActivity says it; cellular is mobile data with no VPN on.
enum PhoneNet { none, cellular, other }

/// The phone's side of the link, as MainActivity says it: [internet] is that some network of it reaches the internet, and
/// [tailscale] that Tailscale is on.
typedef PhoneSide = ({PhoneNet net, bool internet, bool tailscale});

/// The addresses to try for a PC that now says [now]: those, then the ones known from before ([old]), as the PC may be
/// back on another network of its own. Tailscale's are the last to go.
List<String> mergeHosts(List<String> now, List<String> old) => {...now, ...old.where(isTailscale), ...old}.take(8).toList();

/// An address of Tailscale's (100.64.0.0/10).
bool isTailscale(String host) {
  final b = host.split('.').map(int.tryParse).toList();
  return b.length == 4 && b[0] == 100 && (b[1] ?? 0) >= 64 && (b[1] ?? 0) <= 127;
}

const linkGrace = Duration(seconds: 4);
const linkLost = Duration(seconds: 12);

/// The phase [trouble] after the oldest request still without an answer (null: the last one was answered). One slow or
/// lost answer is not shown; [failed] is that the phone could not reach the PC at least once since, and [tailscaleOff] that
/// it could through Tailscale, which is off on the phone.
LinkPhase linkPhase({required Duration? trouble, required bool everOnline, required bool failed, required PhoneNet network, bool internet = true, bool tailscaleOff = false, bool shutdown = false}) {
  if (trouble == null) return everOnline ? LinkPhase.online : LinkPhase.connecting;
  if (failed && network == PhoneNet.none) return LinkPhase.noNetwork;
  if (trouble >= linkLost && shutdown) return LinkPhase.off;
  if (failed && network == PhoneNet.cellular && trouble >= linkGrace) return internet ? LinkPhase.away : LinkPhase.noNetwork;
  if (trouble >= linkLost) return !internet ? LinkPhase.noNetwork : tailscaleOff ? LinkPhase.away : LinkPhase.offline;
  if (!everOnline) return LinkPhase.connecting;
  return trouble >= linkGrace ? LinkPhase.reconnecting : LinkPhase.online;
}

/// Seconds to the next try after [failures] in a row: soon at first, then every 5 with the app on screen, 15 without.
int pollDelay(int failures, {required bool foreground}) {
  if (failures == 0) return foreground ? 2 : 3;
  final most = foreground ? 5 : 15;
  return failures < most ? failures : most;
}

/// The sessions that ended a turn nobody has looked at: [unseen] after the PC went from [before] to [after], with
/// [watching] on screen.
Set<String> unseenAfter(Set<String> unseen, List<Map<String, dynamic>> before, List<Map<String, dynamic>> after, String? watching) {
  bool works(Map<String, dynamic> s) => s['state'] == 'thinking' || s['state'] == 'speaking';
  final worked = {for (final s in before) if (works(s)) '${s['id']}'};
  return {
    for (final s in after)
      if (!works(s) && '${s['id']}' != watching && (unseen.contains('${s['id']}') || worked.contains('${s['id']}'))) '${s['id']}',
  };
}

String _oneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// What the PC sends of a long message (lib\mobile.ps1 Limit-MobileText); it ends in an ellipsis.
const _messageLimit = 6000;

/// The messages sent from here ([outbox], as chat items) that the transcript does not have yet, given the [items] that
/// just came from it. It holds them on one line, a file as a path, and a long one cut. With
/// [history] the items are not only the new ones: what was said well before a message was sent is not it (the phone's
/// clock and the PC's may differ).
List<Map<String, dynamic>> outboxLeft(List<Map<String, dynamic>> outbox, List<Map<String, dynamic>> items, {bool history = false}) {
  final left = [...outbox];
  for (final item in items) {
    if (item['role'] != 'user') continue;
    final raw = '${item['text']}';
    final cut = raw.length > _messageLimit;
    final said = _oneLine(cut ? raw.substring(0, _messageLimit) : raw);
    final at = history ? DateTime.tryParse('${item['at']}') : null;
    final i = left.indexWhere((o) {
      final sent = DateTime.tryParse('${o['at']}');
      if (at != null && sent != null && at.isBefore(sent.subtract(const Duration(minutes: 5)))) return false;
      final parts = splitAttachments('${o['text']}');
      final text = _oneLine(parts.textLines.join(' '));
      return parts.attachments.isEmpty ? (cut ? text.startsWith(said) : said == text) : said.startsWith(text) && said.contains(attachmentMark);
    });
    if (i >= 0) left.removeAt(i);
  }
  return left;
}

/// The chat after a /messages answer: replaced when the PC read the transcript's tail again, else appended.
/// At most [max] items are kept.
List<Map<String, dynamic>> mergeMessages(List<Map<String, dynamic>> current, Map<String, dynamic> answer, {int max = 300}) {
  final items = (answer['items'] as List? ?? []).cast<Map<String, dynamic>>();
  final merged = answer['reset'] == true ? [...items] : [...current, ...items];
  return merged.length > max ? merged.sublist(merged.length - max) : merged;
}

/// The chat with the voice notes in their place by time: each [voices] item (role voice, with its at) goes before the
/// first message said after it. Messages without a time keep their place.
List<Map<String, dynamic>> withVoices(List<Map<String, dynamic>> items, List<Map<String, dynamic>> voices) {
  if (voices.isEmpty) return items;
  DateTime? at(Map<String, dynamic> m) => DateTime.tryParse('${m['at'] ?? ''}');
  final pending = [...voices]..sort((a, b) => (at(a) ?? DateTime(0)).compareTo(at(b) ?? DateTime(0)));
  final out = <Map<String, dynamic>>[];
  var v = 0;
  for (final item in items) {
    final t = at(item);
    while (t != null && v < pending.length && !(at(pending[v]) ?? DateTime(0)).isAfter(t)) {
      out.add(pending[v++]);
    }
    out.add(item);
  }
  out.addAll(pending.skip(v));
  return out;
}

/// The step a hub dropdown takes to go from [current] to [target] (lib\mobile.ps1 MChoice); for an absolute choice,
/// the target's place in the list.
int choiceStep(List<String> keys, String current, String target, {bool absolute = false}) {
  final t = keys.indexOf(target);
  if (absolute) return t;
  final c = keys.indexOf(current);
  return c < 0 ? t : t - c;
}

/// The commands to suggest while [text] is a bare "/word", as the terminal does: the ones whose name holds the word,
/// those starting with it first. None once a space follows (the command was chosen).
List<Map<String, dynamic>> matchCommands(List<Map<String, dynamic>> commands, String text) {
  if (!text.startsWith('/') || text.contains(RegExp(r'\s'))) return [];
  final word = text.toLowerCase();
  final found = commands.where((c) => '${c['name']}'.toLowerCase().contains(word.substring(1))).toList();
  bool starts(Map<String, dynamic> c) => '${c['name']}'.toLowerCase().startsWith(word);
  return [...found.where(starts), ...found.where((c) => !starts(c))];
}

/// The recognizer locale for dictation: the phone's language and region when offered (es_CO for es-CO), else its
/// language in any region, else the phone's own tag (the recognizer may list no languages and still take it), and
/// the recognizer's default only without a phone language.
String? pickDictationLocale(List<String> available, String phoneTag, String? fallback) {
  String norm(String id) => id.replaceAll('-', '_').toLowerCase();
  final phone = norm(phoneTag);
  final language = phone.split('_').first;
  for (final id in available) {
    if (norm(id) == phone) return id;
  }
  for (final id in available) {
    if (norm(id).split('_').first == language) return id;
  }
  return phoneTag.isNotEmpty && phoneTag != 'und' ? phoneTag : fallback;
}

/// Whether who dictates through the PC is done: a pause after their words, not a word in a while, or too long. The PC
/// measures the pause since the text last changed, and a word takes it up to a second.
bool doneTalking({required bool words, required int quietMs, required int heardMs}) => heardMs >= 180000 || quietMs >= (words ? 2200 : 8000);

const attachmentMark = '[phone attachment]';
/// Where the PC writes what an audio says, for Claude (lib\mobile.ps1 Format-MobileUploadText).
const _transcriptMark = '[phone attachment transcript]';
final _attachmentLine = RegExp(r'^\[phone attachment\]\s+(.+)$');
final _attachmentTimestamp = RegExp(r'^\d{8}-\d{6}-');

/// Separates transcript text from the display names of phone attachments.
({List<String> textLines, List<String> attachments}) splitAttachments(String text) {
  final textLines = <String>[];
  final attachments = <String>[];
  for (final line in text.split(RegExp(r'\r?\n'))) {
    if (line.startsWith(_transcriptMark)) continue;
    final path = _attachmentLine.firstMatch(line)?.group(1)?.trim();
    final name = path?.split(RegExp(r'[/\\]')).last.replaceFirst(_attachmentTimestamp, '');
    if (name == null || name.isEmpty) {
      textLines.add(line);
    } else {
      attachments.add(name);
    }
  }
  return (textLines: textLines, attachments: attachments);
}

/// What the chat draws: a day before the first message of each day, each message, and each run of tool calls as
/// one entry (folded into a line until tapped).
class ChatEntry {
  ChatEntry.day(DateTime this.day) : tools = false, items = const [];
  ChatEntry(this.tools, this.items) : day = null;

  final DateTime? day;
  final bool tools;
  final List<Map<String, dynamic>> items;
}

List<ChatEntry> chatEntries(List<Map<String, dynamic>> items) {
  final out = <ChatEntry>[];
  DateTime? lastDay;
  for (final item in items) {
    final at = DateTime.tryParse('${item['at'] ?? ''}')?.toLocal();
    if (at != null) {
      final day = DateTime(at.year, at.month, at.day);
      if (day != lastDay) out.add(ChatEntry.day(day));
      lastDay = day;
    }
    final tool = item['role'] == 'tool';
    if (tool && out.isNotEmpty && out.last.tools) {
      out.last.items.add(item);
    } else {
      out.add(ChatEntry(tool, [item]));
    }
  }
  return out;
}

/// Light Markdown, the text apart from its fenced code blocks (``` lines).
List<({bool code, String text})> splitCodeBlocks(String text) {
  final out = <({bool code, String text})>[];
  final lines = <String>[];
  var code = false;
  void flush() {
    final block = lines.join('\n');
    if (code ? lines.isNotEmpty : block.trim().isNotEmpty) out.add((code: code, text: code ? block : block.trim()));
    lines.clear();
  }

  for (final line in text.split(RegExp(r'\r?\n'))) {
    if (line.trimLeft().startsWith('```')) {
      flush();
      code = !code;
    } else {
      lines.add(line);
    }
  }
  flush();
  return out;
}

/// A heading (# ...) without its marks, and a - or * bullet as •.
({String text, bool heading}) markdownLine(String line) {
  final h = RegExp(r'^\s{0,3}#{1,6}\s+').firstMatch(line);
  if (h != null) return (text: line.substring(h.end), heading: true);
  final b = RegExp(r'^(\s*)[-*]\s+').firstMatch(line);
  if (b != null) return (text: '${b.group(1)}• ${line.substring(b.end)}', heading: false);
  return (text: line, heading: false);
}

/// **bold** and `code` in a line, in order.
List<({String text, bool bold, bool code})> inlineMarks(String line) {
  final out = <({String text, bool bold, bool code})>[];
  var at = 0;
  for (final m in RegExp(r'\*\*(.+?)\*\*|`([^`]+)`').allMatches(line)) {
    if (m.start > at) out.add((text: line.substring(at, m.start), bold: false, code: false));
    out.add(m.group(1) != null ? (text: m.group(1)!, bold: true, code: false) : (text: m.group(2)!, bold: false, code: true));
    at = m.end;
  }
  if (at < line.length) out.add((text: line.substring(at), bold: false, code: false));
  return out;
}

/// What fits under a session's name in its chat: where it works, and its model with the context used. The rest of its
/// status line (environment, cache, cost, time) is in Detalles. Null when the PC sent none.
({String place, String model})? statusParts(Object? status) {
  if (status is! Map) return null;
  String s(String k) => '${status[k] ?? ''}';
  final branch = s('branch').isEmpty ? '' : s('worktree').isEmpty ? s('branch') : '${s('branch')} (${s('worktree')})';
  final context = status['context'];
  return (
    place: [s('folder'), branch].where((p) => p.isNotEmpty).join(' · '),
    model: ['${s('model')} ${s('effort')}'.trim(), if (context is num) '${context.round()}%'].where((p) => p.isNotEmpty).join(' · '),
  );
}

/// The version of GitHub's latest [release] when it is newer than [current] and has the APK, else null.
String? apkUpdate(Object? release, String current) {
  if (release is! Map) return null;
  List<int>? parts(String v) {
    final m = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$').firstMatch(v);
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
  }

  final next = parts('${release['tag_name']}');
  final now = parts(current);
  final assets = release['assets'];
  if (next == null || now == null || assets is! List) return null;
  if (!assets.any((a) => a is Map && a['name'] == 'ClaudeMaxxing.apk')) return null;
  for (var i = 0; i < 3; i++) {
    if (next[i] != now[i]) return next[i] > now[i] ? next.join('.') : null;
  }
  return null;
}

/// What a call reads out of one of Claude's texts: its last 🔊 line, without Markdown, and whether it is a proposal
/// to accept or a question to answer. Null when the text has no such line: the turn is still going.
({String text, bool proposal, bool question})? callReply(String message) {
  final found = RegExp(r'^[ \t>*_]*🔊[ \t:*_]*(.+)$', multiLine: true, unicode: true).allMatches(message);
  if (found.isEmpty) return null;
  final text = speakable(found.last.group(1)!);
  if (text.isEmpty) return null;
  return (
    text: text,
    proposal: RegExp(r'^(propuesta|proposal)\s*:', caseSensitive: false).hasMatch(text),
    question: text.endsWith('?'),
  );
}

/// Text to be heard: no link addresses or Markdown marks, on one line, cut at [max].
String speakable(String text, [int max = 700]) {
  final plain = text
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'[`*#|>]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return plain.length <= max ? plain : '${plain.substring(0, max)}…';
}

/// How a file from the PC is shown: pictures and plain text in the app, anything else in the phone's own apps.
enum FileView { image, text, external }

FileView fileView(String mime) {
  if (mime.startsWith('image/') && mime != 'image/svg+xml') return FileView.image;
  if (mime.startsWith('text/') && mime != 'text/html') return FileView.text;
  return FileView.external;
}

/// A name the phone can save a PC file under: a window title of Pantalla has ':' or '|' and no extension.
String safeFileName(String name, String mime) {
  var safe = name.replaceAll(RegExp(r'[^\w.\- ]', unicode: true), '_').trim();
  if (safe.isEmpty || safe.startsWith('.')) safe = 'file$safe';
  if (safe.length > 80) safe = safe.substring(0, 80);
  final ext = const {'image/jpeg': '.jpg', 'image/png': '.png', 'application/pdf': '.pdf', 'text/plain': '.txt'}[mime];
  final lower = safe.toLowerCase();
  if (ext == null || lower.endsWith(ext) || (ext == '.jpg' && lower.endsWith('.jpeg'))) return safe;
  return '$safe$ext';
}

/// Rows of a section drawn together in a card: its caption above and its notes below.
class ItemGroup {
  ItemGroup([this.header = '', this.right = '']);

  final String header;
  final String right;
  final rows = <Map<String, dynamic>>[];
  final notes = <String>[];
}

/// A section's items (lib\mobile.ps1) in groups. A caption starts one; a muted text is the note of the rows before it,
/// or, with none before, of the ones after.
List<ItemGroup> itemGroups(List<Map<String, dynamic>> items) {
  final out = [ItemGroup()];
  var noted = false;
  for (final item in items) {
    if (item['t'] == 'caption') {
      out.add(ItemGroup('${item['text']}', '${item['right'] ?? ''}'));
      noted = false;
    } else if (item['t'] == 'text' && (item['tone'] == 'muted' || item['tone'] == 'faint')) {
      out.last.notes.add('${item['text']}');
      noted = out.last.rows.isNotEmpty;
    } else {
      if (noted) out.add(ItemGroup());
      noted = false;
      out.last.rows.add(item);
    }
  }
  return [for (final g in out) if (g.header.isNotEmpty || g.rows.isNotEmpty || g.notes.isNotEmpty) g];
}
