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
  static const radius = 6.0;
  static const gap = 12.0;
  static const group = 28.0;
  static const mono = TextStyle(
    fontFamily: 'Cascadia Mono',
    fontFamilyFallback: ['Consolas', 'Microsoft YaHei UI'],
    fontSize: 14,
    height: 1.45,
  );

  static const dark = Desk(
    Color(0xff171a20),
    Color(0xff1c2028),
    Color(0xff1d222b),
    Color(0xffedf0f6),
    Color(0xffacb5c6),
    Color(0xff333b49),
    Color(0xff86a7ff),
    Color(0xff293957),
    Color(0xff71d5a8),
    Color(0xffefc176),
    Color(0xffff9a9f),
  );

  static const light = Desk(
    Color(0xfff3f5f9),
    Color(0xffe9edf4),
    Color(0xfffbfcfe),
    Color(0xff1b2434),
    Color(0xff526077),
    Color(0xffcbd3e0),
    Color(0xff224fbb),
    Color(0xffdce6fc),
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
          seedColor: const Color(0xff305ed1),
          brightness: brightness,
        ).copyWith(
          primary: colors.accent,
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
      fontFamily: 'Segoe UI',
      fontFamilyFallback: const ['Microsoft YaHei UI', 'Microsoft YaHei'],
      focusColor: colors.accent.withValues(alpha: .25),
      hoverColor: colors.accent.withValues(alpha: .10),
      filledButtonTheme: FilledButtonThemeData(
        style: button.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? colors.line
                : const Color(0xff2856ca),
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
          fontWeight: FontWeight.w600,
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
        builders: {TargetPlatform.windows: _InstantTransitions()},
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
  const Panel({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Desk.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.line),
        color: colors.panel,
        borderRadius: BorderRadius.circular(Desk.radius),
      ),
      child: child,
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(label, style: Theme.of(context).textTheme.headlineMedium),
  );
}
