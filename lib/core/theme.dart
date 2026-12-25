
import 'package:material_ui/material_ui.dart';

/// Design tokens.
///
/// Base palette is surgical-drape green on cool neutrals. Investigation
/// categories borrow the colour language every clinician already knows: the
/// caps on blood-collection tubes. The typeface is Atkinson Hyperlegible,
/// drawn so that 0/O, 1/l/I and 5/S can't be confused.
class Dc extends ThemeExtension<Dc> {
  const Dc({
    required this.bg,
    required this.surface,
    required this.sunken,
    required this.ink,
    required this.ink2,
    required this.line,
    required this.primary,
    required this.onPrimary,
    required this.tint,
    required this.hero,
    required this.onHero,
    required this.onHero2,
    required this.danger,
    required this.warn,
    required this.ok,
  });

  final Color bg, surface, sunken, ink, ink2, line;
  final Color primary, onPrimary, tint;
  final Color hero, onHero, onHero2;
  final Color danger, warn, ok;

  static const light = Dc(
    bg: Color(0xFFF3F6F5),
    surface: Color(0xFFFFFFFF),
    sunken: Color(0xFFE9EEEC),
    ink: Color(0xFF13211E),
    ink2: Color(0xFF52625E),
    line: Color(0xFFDBE3E0),
    primary: Color(0xFF0E5146),
    onPrimary: Color(0xFFFFFFFF),
    tint: Color(0xFFDCEBE6),
    hero: Color(0xFF0D3F38),
    onHero: Color(0xFFF2F8F6),
    onHero2: Color(0xFFA9C9C1),
    danger: Color(0xFFB3261E),
    warn: Color(0xFF8A5300),
    ok: Color(0xFF1F6B3B),
  );

  static const dark = Dc(
    bg: Color(0xFF0B1211),
    surface: Color(0xFF141E1C),
    sunken: Color(0xFF1C2826),
    ink: Color(0xFFE6EEEB),
    ink2: Color(0xFF9DB0AB),
    line: Color(0xFF26332F),
    primary: Color(0xFF86D3C1),
    onPrimary: Color(0xFF06231D),
    tint: Color(0xFF1B332D),
    hero: Color(0xFF12302A),
    onHero: Color(0xFFEAF4F1),
    onHero2: Color(0xFF94B8AF),
    danger: Color(0xFFFF9A90),
    warn: Color(0xFFF0B45C),
    ok: Color(0xFF86D49E),
  );

  @override
  Dc copyWith() => this;

  @override
  Dc lerp(Dc? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Dc(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      sunken: l(sunken, other.sunken),
      ink: l(ink, other.ink),
      ink2: l(ink2, other.ink2),
      line: l(line, other.line),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      tint: l(tint, other.tint),
      hero: l(hero, other.hero),
      onHero: l(onHero, other.onHero),
      onHero2: l(onHero2, other.onHero2),
      danger: l(danger, other.danger),
      warn: l(warn, other.warn),
      ok: l(ok, other.ok),
    );
  }
}

const _sans = 'Atkinson';
const _mono = 'AtkinsonMono';

TextStyle _style(double size, int weight, {double height = 1.35, double spacing = 0}) => TextStyle(
      fontFamily: _sans,
      fontSize: size,
      height: height,
      letterSpacing: spacing,
      fontWeight: FontWeight.values[(weight ~/ 100).clamp(1, 9) - 1],
      fontVariations: [FontVariation('wght', weight.toDouble())],
    );

/// Type scale. Use through `context.t` so colour follows the theme.
class DcText {
  const DcText(this.dc);
  final Dc dc;

  TextStyle get display => _style(28, 700, height: 1.12, spacing: -0.4).copyWith(color: dc.ink);
  TextStyle get title => _style(21, 700, height: 1.2, spacing: -0.2).copyWith(color: dc.ink);
  TextStyle get heading => _style(16.5, 650, height: 1.25).copyWith(color: dc.ink);
  TextStyle get body => _style(15.5, 400, height: 1.45).copyWith(color: dc.ink);
  TextStyle get bodyStrong => _style(15.5, 600, height: 1.4).copyWith(color: dc.ink);
  TextStyle get small => _style(13.5, 400, height: 1.38).copyWith(color: dc.ink2);
  TextStyle get smallStrong => _style(13.5, 600, height: 1.38).copyWith(color: dc.ink);
  TextStyle get micro => _style(12, 550, height: 1.25).copyWith(color: dc.ink2);

  /// Values, times, record numbers: monospaced so digits line up.
  TextStyle mono(double size, {int weight = 500, Color? color}) => TextStyle(
        fontFamily: _mono,
        fontSize: size,
        height: 1.2,
        color: color ?? dc.ink,
        fontWeight: FontWeight.values[(weight ~/ 100).clamp(1, 9) - 1],
        fontVariations: [FontVariation('wght', weight.toDouble())],
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

extension DcContext on BuildContext {
  Dc get dc => Theme.of(this).extension<Dc>()!;
  DcText get t => DcText(dc);
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

ThemeData buildTheme(Brightness brightness) {
  final dc = brightness == Brightness.dark ? Dc.dark : Dc.light;
  final t = DcText(dc);
  final scheme = ColorScheme.fromSeed(seedColor: dc.primary, brightness: brightness).copyWith(
    primary: dc.primary,
    onPrimary: dc.onPrimary,
    primaryContainer: dc.tint,
    onPrimaryContainer: dc.ink,
    secondary: dc.primary,
    onSecondary: dc.onPrimary,
    secondaryContainer: dc.tint,
    onSecondaryContainer: dc.ink,
    surface: dc.surface,
    onSurface: dc.ink,
    onSurfaceVariant: dc.ink2,
    surfaceContainerLowest: dc.surface,
    surfaceContainerLow: dc.surface,
    surfaceContainer: dc.surface,
    surfaceContainerHigh: dc.surface,
    surfaceContainerHighest: dc.sunken,
    outline: dc.line,
    outlineVariant: dc.line,
    error: dc.danger,
    surfaceTint: Colors.transparent,
  );
  final radius = BorderRadius.circular(12);
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c, width: w));

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: _sans,
    scaffoldBackgroundColor: dc.bg,
    extensions: [dc],
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(color: dc.line, thickness: 1, space: 1),
    textTheme: TextTheme(
      displaySmall: t.display,
      headlineMedium: t.display,
      headlineSmall: t.title,
      titleLarge: t.title,
      titleMedium: t.heading,
      titleSmall: t.smallStrong,
      bodyLarge: t.body,
      bodyMedium: t.body,
      bodySmall: t.small,
      labelLarge: t.bodyStrong,
      labelMedium: t.smallStrong,
      labelSmall: t.micro,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: dc.bg,
      foregroundColor: dc.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: t.title,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dc.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(dc.line),
      enabledBorder: border(dc.line),
      focusedBorder: border(dc.primary, 1.6),
      errorBorder: border(dc.danger),
      focusedErrorBorder: border(dc.danger, 1.6),
      labelStyle: t.body.copyWith(color: dc.ink2),
      floatingLabelStyle: t.small.copyWith(color: dc.primary),
      hintStyle: t.body.copyWith(color: dc.ink2),
      helperStyle: t.small,
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        textStyle: t.bodyStrong,
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 18),
      ),
    ),
    // Off has to be visible too: the hairline colour is too faint for a control.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) || s.contains(WidgetState.selected) ? null : dc.ink2),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) || s.contains(WidgetState.selected) ? null : dc.ink2),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 50),
        foregroundColor: dc.ink,
        backgroundColor: dc.surface,
        side: BorderSide(color: dc.line),
        textStyle: t.bodyStrong,
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: dc.primary,
        textStyle: t.bodyStrong,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: dc.surface,
      selectedColor: dc.primary,
      side: BorderSide(color: dc.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: t.smallStrong,
      secondaryLabelStyle: t.smallStrong.copyWith(color: dc.onPrimary),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dc.bg,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: dc.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dc.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: t.title,
      contentTextStyle: t.body,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dc.ink,
      contentTextStyle: t.body.copyWith(color: dc.bg),
      actionTextColor: brightness == Brightness.dark ? dc.hero : const Color(0xFF86D3C1),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: dc.ink,
      unselectedLabelColor: dc.ink2,
      indicatorColor: dc.primary,
      dividerColor: dc.line,
      labelStyle: t.bodyStrong,
      unselectedLabelStyle: t.body,
    ),
    listTileTheme: ListTileThemeData(iconColor: dc.ink2, titleTextStyle: t.bodyStrong, subtitleTextStyle: t.small),
  );
}
