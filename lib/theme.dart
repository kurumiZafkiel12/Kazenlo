import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'visuals.dart';

import 'package:material_ui/material_ui.dart';

class Desk {
  const Desk(
    this.canvas,
    this.rail,
    this.panel,
    this.ink,
    this.muted,
    this.line,
    this.accent,
    this.selection,
    this.good,
    this.warn,
    this.bad,
  );

  final Color canvas,
      rail,
      panel,
      ink,
      muted,
      line,
      accent,
      selection,
      good,
      warn,
      bad;
  static const radius = 14.0;
  static const blurSigma = 10.0;
  static const commandMaxWidth = 1280.0;
  static const commandHeight = 56.0;
  static const kicker = TextStyle(
    fontSize: 11,
    letterSpacing: 2,
    fontWeight: FontWeight.w700,
  );
  static const gap = 12.0;
  static const group = 28.0;
  static const mono = TextStyle(
    fontFamily: 'Cascadia Mono',
    fontFamilyFallback: ['Consolas', 'DejaVu Sans Mono', 'Noto Sans CJK SC'],
    fontSize: 14,
    height: 1.45,
  );

  static const dark = Desk(
    Color(0xff0c151c),
    Color(0xff14242c),
    Color(0xff162730),
    Color(0xffe7f3f5),
    Color(0xffaec1c9),
    Color(0xff39515a),
    Color(0xff87e2d6),
    Color(0xff234844),
    Color(0xff71d5a8),
    Color(0xffefc176),
    Color(0xffff9a9f),
  );

  static const light = Desk(
    Color(0xffeaf2f3),
    Color(0xffe3efef),
    Color(0xffffffff),
    Color(0xff172c34),
    Color(0xff486069),
    Color(0xffb7cdd0),
    Color(0xff075c57),
    Color(0xffcae9e4),
    Color(0xff176743),
    Color(0xff795000),
    Color(0xffa32f39),
  );

  static Desk of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  static ThemeData theme(Brightness brightness) {
    final colors = brightness == Brightness.dark ? dark : light;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff187c71),
          brightness: brightness,
        ).copyWith(
          primary: colors.accent,
          onPrimary: brightness == Brightness.dark
              ? colors.canvas
              : Colors.white,
          secondaryContainer: colors.selection,
          onSecondaryContainer: colors.accent,
          surface: colors.panel,
          onSurface: colors.ink,
          onSurfaceVariant: colors.muted,
          outline: colors.line,
          error: colors.bad,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    WidgetStateProperty<Color?> overlay(Color color) =>
        WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return color.withValues(alpha: .22);
          }
          if (states.contains(WidgetState.focused)) {
            return color.withValues(alpha: .20);
          }
          if (states.contains(WidgetState.hovered)) {
            return color.withValues(alpha: .10);
          }
          return null;
        });
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(42, 40)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      shape: WidgetStatePropertyAll(shape),
      overlayColor: overlay(colors.accent),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontWeight: FontWeight.w600),
      ),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.canvas,
      fontFamily: Platform.isWindows ? 'Segoe UI' : null,
      fontFamilyFallback: const [
        'Microsoft YaHei UI',
        'Microsoft YaHei',
        'Noto Sans CJK SC',
        'WenQuanYi Zen Hei',
      ],
      focusColor: colors.accent.withValues(alpha: .25),
      hoverColor: colors.accent.withValues(alpha: .10),
      filledButtonTheme: FilledButtonThemeData(
        style: button.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? colors.line
                : const Color(0xff11655e),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? colors.muted
                : Colors.white,
          ),
          overlayColor: overlay(Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button.copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.focused)
                  ? colors.accent
                  : colors.line,
              width: states.contains(WidgetState.focused) ? 2 : 1,
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: button),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(38, 38)),
          shape: WidgetStatePropertyAll(shape),
          overlayColor: overlay(colors.accent),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.panel,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: colors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: colors.accent, width: 2),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      dividerTheme: DividerThemeData(
        color: colors.line,
        thickness: 1,
        space: 1,
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: colors.ink,
          fontSize: 30,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: colors.ink,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: TextStyle(color: colors.ink, fontSize: 14, height: 1.42),
        labelLarge: TextStyle(fontSize: 14, color: colors.ink),
        bodySmall: TextStyle(color: colors.muted, fontSize: 13, height: 1.42),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: _InstantTransitions(),
          TargetPlatform.linux: _InstantTransitions(),
        },
      ),
    );
  }
}

class _InstantTransitions extends PageTransitionsBuilder {
  const _InstantTransitions();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class Panel extends StatelessWidget {
  const Panel({required this.child, this.command = false, super.key});
  final Widget child;
  final bool command;

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    final visuals = WorkspaceVisuals.of(context);
    final glass = (visuals?.glass ?? false) && !(visuals?.compact ?? false);
    final base = command ? colors.rail : colors.panel;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: glass ? null : base,
        gradient: glass
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    colors.ink.withValues(alpha: .05),
                    base,
                  ).withValues(alpha: dark ? .86 : .74),
                  base.withValues(alpha: dark ? .68 : .55),
                ],
              )
            : null,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(Desk.radius),
      ),
      child: child,
    );
  }
}

/// The sole backdrop filter. Its clip and the fixed strip dimensions bound
/// the filtered area; content panels only use a translucent fill.
class CommandGlass extends StatelessWidget {
  const CommandGlass({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final blur = WorkspaceVisuals.of(context)?.blur ?? false;
    final surface = Panel(command: true, child: child);
    if (!blur) return surface;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Desk.radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: Desk.blurSigma,
          sigmaY: Desk.blurSigma,
        ),
        child: surface,
      ),
    );
  }
}

class WorkspaceBackdrop extends StatelessWidget {
  const WorkspaceBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    if (!(WorkspaceVisuals.of(context)?.blur ?? false)) {
      return const SizedBox.expand();
    }
    final colors = Desk.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, .48, .72, 1],
            colors: [
              dark ? const Color(0xff244652) : const Color(0xffb6ded8),
              colors.canvas,
              dark ? const Color(0xff12242f) : const Color(0xffd9e7f4),
              colors.canvas,
            ],
          ),
        ),
        child: CustomPaint(painter: _WorkspaceLines(colors.line)),
      ),
    );
  }
}

class _WorkspaceLines extends CustomPainter {
  const _WorkspaceLines(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .22)
      ..strokeWidth = 1;
    for (var x = 16.0; x < size.width; x += 64) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 16.0; y < size.height; y += 64) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_WorkspaceLines oldDelegate) => oldDelegate.color != color;
}

class Notice extends StatelessWidget {
  const Notice({
    required this.title,
    required this.message,
    this.isError = false,
    this.actions = const [],
    super.key,
  });

  final String title;
  final String message;
  final bool isError;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    final tone = isError ? colors.bad : colors.accent;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(tone.withValues(alpha: .07), colors.panel),
        border: Border.all(color: tone.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(Desk.radius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isError ? Icons.error_outline : Icons.info_outline,
                        size: 19,
                        color: tone,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: tone,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(message),
                ],
              ),
            ),
            if (actions.isNotEmpty) Wrap(spacing: 8, children: actions),
          ],
        ),
      ),
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(
    this.label, {
    required this.indexLabel,
    this.detail,
    super.key,
  });
  final String label, indexLabel;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Desk.of(context);
    final compact = WorkspaceVisuals.of(context)?.compact ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[
          ExcludeSemantics(
            child: Text(
              indexLabel,
              style: Desk.kicker.copyWith(color: colors.accent),
            ),
          ),
          const SizedBox(height: 4),
        ],
        Semantics(
          header: true,
          child: Text(
            label,
            style: compact ? text.titleLarge : text.headlineMedium,
          ),
        ),
        if (detail case final description?) ...[
          const SizedBox(height: 3),
          Text(description, style: text.bodySmall),
        ],
      ],
    );
  }
}
