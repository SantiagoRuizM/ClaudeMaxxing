// The app's look, after Apple's guidelines: a grouped background with inset cards, large titles, one accent (Claude's
// orange) and system colors for what means something. Every text keeps 4.5:1 or more on its card and on the background.
import 'package:flutter/material.dart';

abstract final class Tint {
  static const _pairs = {
    'orange': (Color(0xFFC2512B), Color(0xFFD97757)),
    'blue': (Color(0xFF0A6CD6), Color(0xFF0A84FF)),
    'green': (Color(0xFF248A3D), Color(0xFF30A14E)),
    'indigo': (Color(0xFF5856D6), Color(0xFF5E5CE6)),
    'pink': (Color(0xFFD30F45), Color(0xFFE0355F)),
    'teal': (Color(0xFF0E7C8B), Color(0xFF1E93A3)),
    'gray': (Color(0xFF6C6C70), Color(0xFF636366)),
    'purple': (Color(0xFF8944AB), Color(0xFFA550C7)),
  };
  static Color of(BuildContext context, String name) {
    final (light, dark) = _pairs[name] ?? _pairs['gray']!;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

/// Fine, take care and wrong, as text or a dot.
Color okColor(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF30D158) : const Color(0xFF1F7A35);
Color warnColor(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xFFFF9F0A) : const Color(0xFFA85100);

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final ink = dark ? Colors.white : const Color(0xFF1C1C1E);
  final card = dark ? const Color(0xFF1C1C1E) : Colors.white;
  final raised = dark ? const Color(0xFF2C2C2E) : const Color(0xFFE9E9EE);
  final accent = dark ? const Color(0xFFD97757) : const Color(0xFFB24D2E);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFD97757), brightness: brightness).copyWith(
    primary: accent,
    onPrimary: dark ? const Color(0xFF1C1C1E) : Colors.white,
    surface: dark ? Colors.black : const Color(0xFFF2F2F7),
    onSurface: ink,
    onSurfaceVariant: dark ? const Color(0xFF9E9EA6) : const Color(0xFF636368),
    outlineVariant: dark ? const Color(0xFF38383A) : const Color(0xFFC6C6C8),
    surfaceContainer: card,
    surfaceContainerLow: card,
    surfaceContainerHigh: raised,
    surfaceContainerHighest: raised,
    error: dark ? const Color(0xFFFF6961) : const Color(0xFFD70015),
    onError: dark ? const Color(0xFF1C1C1E) : Colors.white,
  );
  TextStyle size(double s, [FontWeight w = FontWeight.w400]) => TextStyle(fontSize: s, fontWeight: w, letterSpacing: s >= 28 ? -0.4 : -0.1);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    textTheme: TextTheme(
      displaySmall: size(34, FontWeight.w700),
      headlineMedium: size(28, FontWeight.w700),
      headlineSmall: size(22, FontWeight.w600),
      titleLarge: size(20, FontWeight.w600),
      titleMedium: size(17, FontWeight.w600),
      titleSmall: size(15, FontWeight.w600),
      bodyLarge: size(17),
      bodyMedium: size(15),
      bodySmall: size(13),
      labelLarge: size(16, FontWeight.w600),
      labelMedium: size(13),
      labelSmall: size(11, FontWeight.w500),
    ),
  );
  final text = base.textTheme;
  return base.copyWith(
    // Pages slide in from the side and go back with a swipe from the edge.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      centerTitle: true,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleMedium,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 0.5, space: 0.5),
    navigationBarTheme: NavigationBarThemeData(
      height: 58,
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 26, color: s.contains(WidgetState.selected) ? accent : scheme.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(fontWeight: FontWeight.w600, color: s.contains(WidgetState.selected) ? accent : scheme.onSurfaceVariant)),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? (dark ? const Color(0xFF30B152) : const Color(0xFF2A9D47)) : dark ? const Color(0xFF39393D) : raised),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: const WidgetStatePropertyAll(Icon(Icons.circle, color: Colors.white)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 50), textStyle: text.labelLarge, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF3A3A3C) : const Color(0xFF2C2C2E),
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogTheme(backgroundColor: raised, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    popupMenuTheme: PopupMenuThemeData(color: raised, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), labelTextStyle: WidgetStatePropertyAll(text.bodyLarge)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7), surfaceTintColor: Colors.transparent),
  );
}

/// A yes or no before something that is not undone; [danger] writes the yes in red.
Future<bool> confirm(BuildContext context, String question, {required String yes, required String no, bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(question, style: Theme.of(context).textTheme.bodyLarge),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(no)),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes, style: TextStyle(fontWeight: FontWeight.w600, color: danger ? Theme.of(context).colorScheme.error : null)),
          ),
        ],
      ),
    ) ??
    false;

/// Groups on a sheet, whose ground is the color of a card: here the cards take the raised one.
Widget onSheet(BuildContext context, String title, Widget child) {
  final theme = Theme.of(context);
  final card = theme.brightness == Brightness.dark ? theme.colorScheme.surfaceContainerHigh : Colors.white;
  return Theme(
    data: theme.copyWith(colorScheme: theme.colorScheme.copyWith(surfaceContainer: card)),
    child: SafeArea(
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleLarge))),
          child,
        ]),
      ),
    ),
  );
}

/// A word at the bottom, in the place of the one before.
void say(ScaffoldMessengerState messenger, String text) {
  if (text.isEmpty) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Rows together in an inset card, a hairline between them, with what they are above and a note below.
class Group extends StatelessWidget {
  const Group({super.key, this.header = '', this.headerRight = '', this.footer = '', this.inset = 16, required this.children});

  final String header;
  final String headerRight;
  final String footer;
  final double inset; // where the line between rows starts: 60 with icons
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (header.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
            child: Row(children: [
              Expanded(child: Semantics(header: true, child: Text(header.toUpperCase(), style: note))),
              if (headerRight.isNotEmpty) Flexible(child: Text(headerRight, textAlign: TextAlign.end, style: note)),
            ]),
          ),
        if (children.isNotEmpty)
          Material(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, child) in children.indexed) ...[if (i > 0) Divider(indent: inset), child],
            ]),
          ),
        if (footer.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 7, 16, 0), child: Text(footer, style: note)),
      ]),
    );
  }
}

/// The white symbol on a colored tile of a menu row.
class TileIcon extends StatelessWidget {
  const TileIcon(this.icon, this.tint, {super.key});

  final IconData icon;
  final String tint;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: Tint.of(context, tint), borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, size: 19, color: Colors.white),
      );
}

/// A row of a [Group]: 48 high at least, so a thumb hits it.
class Cell extends StatelessWidget {
  const Cell({super.key, required this.title, this.leading, this.subtitle = '', this.value = '', this.trailing, this.onTap, this.enabled = true, this.color, this.chevron = false, this.subtitleColor});

  final String title;
  final Widget? leading;
  final String subtitle;
  final String value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool chevron;
  final Color? color;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(title, style: theme.textTheme.bodyLarge?.copyWith(color: color)),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: subtitleColor ?? muted, height: 1.3)),
                    ),
                ]),
              ),
              if (value.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: Text(value, maxLines: 2, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                  ),
                ),
              if (trailing != null) Padding(padding: const EdgeInsets.only(left: 10), child: trailing),
              if (chevron) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.chevron_right, size: 20, color: muted.withOpacity(0.7))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A row with a switch, all of it a target.
class SwitchCell extends StatelessWidget {
  const SwitchCell({super.key, required this.title, required this.on, required this.onChanged, this.leading, this.subtitle = ''});

  final String title;
  final String subtitle;
  final bool on;
  final Widget? leading;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Cell(
          title: title,
          subtitle: subtitle,
          leading: leading,
          enabled: onChanged != null,
          onTap: () => onChanged?.call(!on),
          trailing: Switch(value: on, onChanged: onChanged),
        ),
      );
}

/// A tab's top: its title, large until the page scrolls, with [below] (the connection) under it and [action] at the end.
class LargeHeader extends SliverPersistentHeaderDelegate {
  const LargeHeader({required this.title, required this.top, required this.below, this.action});

  final String title;
  final double top; // the status bar
  final Widget below;
  final Widget? action;

  static const _bar = 48.0;
  static const tall = 104.0;

  @override
  double get minExtent => top + _bar;
  @override
  double get maxExtent => top + tall;

  @override
  bool shouldRebuild(LargeHeader oldDelegate) =>
      oldDelegate.title != title || oldDelegate.top != top || oldDelegate.below != below || oldDelegate.action != action;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final theme = Theme.of(context);
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: t < 1 ? Colors.transparent : theme.colorScheme.outlineVariant, width: 0.5)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top, 8, 0),
        child: Stack(children: [
          Positioned(
            left: 0,
            top: 6 + (1 - t) * 2,
            child: Transform.scale(
              alignment: Alignment.topLeft,
              scale: 1 - 0.35 * t,
              child: Semantics(header: true, child: Text(title, style: theme.textTheme.displaySmall)),
            ),
          ),
          if (action != null) Positioned(right: 0, top: 0, height: _bar, child: Center(child: action)),
          // Collapsed, the connection moves beside the title: it is always in sight.
          Positioned(right: t < 0.5 ? null : (action == null ? 8 : 52), left: t < 0.5 ? 0 : null, top: t < 0.5 ? 54 - shrinkOffset * 0.6 : 8, child: Opacity(opacity: (2 * t - 1).abs().clamp(0.0, 1.0), child: below)),
        ]),
      ),
    );
  }
}
