import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const cyan = Color(0xFF22D3EE);
const _violet = Color(0xFF8B5CF6);

/// Títulos em Sora; texto corrido em Figtree.
TextStyle display(BuildContext c, double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
    TextStyle(fontFamily: 'Sora', fontSize: size, fontWeight: weight, height: 1.2, letterSpacing: -0.4, color: color ?? Theme.of(c).colorScheme.onSurface);

ThemeData sonoraTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  const accent = _violet;
  // Texto e ícones na cor de destaque precisam de contraste sobre o fundo claro ou escuro.
  final hsl = HSLColor.fromColor(accent);
  final primary = dark ? accent : hsl.withSaturation(hsl.saturation * 0.82).withLightness((hsl.lightness - 0.09).clamp(0.3, 0.56)).toColor();
  final onAccent = primary.computeLuminance() > 0.36 ? const Color(0xFF14101F) : Colors.white;
  final bg = dark ? const Color(0xFF0D0D14) : const Color(0xFFF8F9FC);
  final surface = dark ? const Color(0xFF171720) : Colors.white;
  final text = dark ? const Color(0xFFF5F5F7) : const Color(0xFF15131F);
  final muted = dark ? const Color(0xFF9CA3AF) : const Color(0xFF565B6B);
  final line = dark ? const Color(0xFF2A2A37) : const Color(0xFFE2E4EC);
  // Campos e escolhas precisam de um contorno que se veja; cartões ficam com a linha suave.
  final edge = dark ? const Color(0xFF686C7C) : const Color(0xFF8A8FA0);

  final scheme = ColorScheme(
    brightness: brightness, primary: primary, onPrimary: onAccent,
    primaryContainer: Color.alphaBlend(primary.withValues(alpha: dark ? 0.22 : 0.12), surface), onPrimaryContainer: dark ? Color.lerp(primary, Colors.white, 0.6)! : Color.lerp(primary, Colors.black, 0.35)!,
    secondary: dark ? cyan : const Color(0xFF0E7F92), onSecondary: dark ? const Color(0xFF05262C) : Colors.white,
    secondaryContainer: Color.alphaBlend(primary.withValues(alpha: dark ? 0.22 : 0.12), surface), onSecondaryContainer: text,
    error: dark ? const Color(0xFFFF8A8A) : const Color(0xFFB3261E), onError: dark ? const Color(0xFF3B0A0A) : Colors.white,
    surface: bg, onSurface: text, onSurfaceVariant: muted, outline: muted, outlineVariant: line,
    surfaceContainerLowest: bg, surfaceContainerLow: surface, surfaceContainer: surface,
    surfaceContainerHigh: dark ? const Color(0xFF20202C) : const Color(0xFFF0F1F7), surfaceContainerHighest: dark ? const Color(0xFF2A2A37) : const Color(0xFFE6E8F0),
    inverseSurface: dark ? const Color(0xFFF5F5F7) : const Color(0xFF23212E), onInverseSurface: dark ? const Color(0xFF15131F) : const Color(0xFFF5F5F7),
    inversePrimary: accent, shadow: Colors.black, scrim: Colors.black,
  );
  final fill = dark ? const Color(0xFF7847EB) : primary; // o violeta da marca não dá contraste com texto branco no tema escuro
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Figtree', scaffoldBackgroundColor: bg, splashFactory: InkSparkle.splashFactory);
  final pill = Color.alphaBlend(primary.withValues(alpha: dark ? 0.3 : 0.16), surface);
  const round = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)));
  TextStyle title(double s) => TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.w600, fontSize: s, color: text, letterSpacing: -0.2);
  return base.copyWith(
    appBarTheme: AppBarTheme(backgroundColor: bg, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: title(19),
        systemOverlayStyle: SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent, systemNavigationBarContrastEnforced: false,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark, systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: fill, minimumSize: const Size(64, 52), shape: round, textStyle: const TextStyle(fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w600))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52), shape: round, foregroundColor: text, side: BorderSide(color: edge, width: 1.2),
        textStyle: const TextStyle(fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w600))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: scheme.onPrimaryContainer, minimumSize: const Size(48, 48), textStyle: const TextStyle(fontFamily: 'Figtree', fontSize: 15, fontWeight: FontWeight.w600))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: surface, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), hintStyle: TextStyle(color: muted),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: edge)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: edge)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: primary, width: 2))),
    segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(minimumSize: const WidgetStatePropertyAll(Size(48, 48)), side: WidgetStatePropertyAll(BorderSide(color: edge)), shape: const WidgetStatePropertyAll(round),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? pill : surface), foregroundColor: WidgetStatePropertyAll(text))),
    chipTheme: ChipThemeData(backgroundColor: surface, selectedColor: scheme.primaryContainer, side: BorderSide(color: edge), showCheckmark: false, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))), labelStyle: TextStyle(fontFamily: 'Figtree', fontSize: 14, fontWeight: FontWeight.w500, color: text)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent, showDragHandle: true, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
    dialogTheme: DialogThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))), titleTextStyle: title(19)),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: round),
    listTileTheme: ListTileThemeData(selectedColor: dark ? const Color(0xFFA78BFA) : primary, iconColor: muted, contentPadding: const EdgeInsets.symmetric(horizontal: 16), titleTextStyle: TextStyle(fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w500, color: text),
        subtitleTextStyle: TextStyle(fontFamily: 'Figtree', fontSize: 13.5, color: muted, height: 1.35)),
    dividerTheme: DividerThemeData(color: line, space: 1),
    sliderTheme: SliderThemeData(activeTrackColor: primary, thumbColor: primary, inactiveTrackColor: scheme.surfaceContainerHighest),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: scheme.surfaceContainerHighest),
  );
}
