import 'package:material_ui/material_ui.dart';

/// Amber always means "awake"; periwinkle always means "asleep".
class Tones extends ThemeExtension<Tones> {
  const Tones({required this.awake, required this.awakeSoft, required this.asleep, required this.asleepSoft, required this.muted});
  final Color awake, awakeSoft, asleep, asleepSoft, muted;

  static const light = Tones(
    awake: Color(0xFF8A5300),
    awakeSoft: Color(0xFFFFE6BF),
    asleep: Color(0xFF4A4DB8),
    asleepSoft: Color(0xFFE3E3FB),
    muted: Color(0xFF5F6078),
  );
  static const dark = Tones(
    awake: Color(0xFFF5B34C),
    awakeSoft: Color(0xFF3B2E18),
    asleep: Color(0xFFABADFF),
    asleepSoft: Color(0xFF272947),
    muted: Color(0xFFA5A6BD),
  );

  static Tones of(BuildContext c) => Theme.of(c).extension<Tones>()!;

  @override
  Tones copyWith() => this;
  @override
  Tones lerp(Tones? o, double t) => o == null
      ? this
      : Tones(
          awake: Color.lerp(awake, o.awake, t)!,
          awakeSoft: Color.lerp(awakeSoft, o.awakeSoft, t)!,
          asleep: Color.lerp(asleep, o.asleep, t)!,
          asleepSoft: Color.lerp(asleepSoft, o.asleepSoft, t)!,
          muted: Color.lerp(muted, o.muted, t)!,
        );
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final ink = dark ? const Color(0xFFF3F2FA) : const Color(0xFF1D1E2C);
  final page = dark ? const Color(0xFF14151F) : const Color(0xFFF3F3F9);
  final card = dark ? const Color(0xFF1E1F2D) : Colors.white;
  final tones = dark ? Tones.dark : Tones.light;
  final line = dark ? const Color(0xFF34364B) : const Color(0xFFDCDCE9);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF5C5FC9), brightness: b).copyWith(
    primary: ink,
    onPrimary: page,
    secondaryContainer: tones.asleepSoft,
    onSecondaryContainer: ink,
    surface: page,
    onSurface: ink,
    onSurfaceVariant: tones.muted,
    surfaceContainerLowest: card,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: card,
    outline: tones.muted,
    outlineVariant: line,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Figtree', extensions: [tones]);
  final text = base.textTheme.copyWith(
    headlineMedium: base.textTheme.headlineMedium!.copyWith(fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.15),
    titleLarge: base.textTheme.titleLarge!.copyWith(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.2),
    titleMedium: base.textTheme.titleMedium!.copyWith(fontSize: 16.5, fontWeight: FontWeight.w600, letterSpacing: 0),
    bodyLarge: base.textTheme.bodyLarge!.copyWith(fontSize: 16.5, letterSpacing: 0),
    bodyMedium: base.textTheme.bodyMedium!.copyWith(fontSize: 15, letterSpacing: 0, height: 1.4),
    bodySmall: base.textTheme.bodySmall!.copyWith(fontSize: 13.5, letterSpacing: 0, color: tones.muted),
  );
  final round = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const tall = Size(64, 52);
  final label = text.titleMedium!.copyWith(fontSize: 16, color: null);
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: page,
    appBarTheme: AppBarTheme(backgroundColor: page, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: text.titleLarge),
    cardTheme: CardThemeData(color: card, elevation: 0, margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: tall, shape: round, textStyle: label)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: tall, shape: round, textStyle: label, side: BorderSide(color: line))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), textStyle: label)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: ink, foregroundColor: page, elevation: 0, highlightElevation: 0, shape: round, extendedTextStyle: label),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: line)),
    ),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: page, elevation: 0, indicatorColor: tones.asleepSoft, height: 68),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: round, backgroundColor: ink, contentTextStyle: text.bodyMedium!.copyWith(color: page)),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
  );
}
