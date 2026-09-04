import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/app_scrollbar_theme.dart';

class AppTheme {
  static const ColorScheme colorScheme = ColorScheme(
    brightness: Brightness.light,

    // Core Brand (Logo)
    primary: Color(0xFFEE0036),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFFFD9DE), // Tonalità 90 per sfondi card/chip
    onPrimaryContainer: Color(0xFF40000A), // Tonalità 10 per massimo contrasto
    // Brand Accent 1 (Sito: Azzurro Cielo)
    secondary: Color(0xFF0288D1), // Cyan/Blue equilibrato per leggibilità
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFC1E8FF),
    onSecondaryContainer: Color(0xFF001E2E),

    // Brand Accent 2 (Sito: Verde Prato)
    tertiary: Color(0xFF388E3C), // Verde naturale con luminanza bilanciata
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFB8F3B9),
    onTertiaryContainer: Color(0xFF002105),

    // Superfici (Sfondo logo)
    surface: Color(0xFFFEFEFE),
    onSurface: Color(
      0xFF1A1C1E,
    ), // Grigio scuro desaturato (evita l'halation effect del nero puro)
    surfaceContainerHighest: Color(0xFFE1E2E4), // Sfondi alternativi
    onSurfaceVariant: Color(0xFF43474E), // Testo secondario (es. label, icone)
    // Stati di Errore (Standard M3)
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
  );

  static ThemeData get lightTheme {
    final baseTextTheme = GoogleFonts.outfitTextTheme(
      ThemeData.light().textTheme,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      textTheme: baseTextTheme.copyWith(
        // Force Neuropol on all headings and use an ULTRA-LARGE scale
        displayLarge: baseTextTheme.displayLarge?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 64,
          fontWeight: FontWeight.bold,
        ),
        displayMedium: baseTextTheme.displayMedium?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 52,
          fontWeight: FontWeight.bold,
        ),
        displaySmall: baseTextTheme.displaySmall?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 44,
          fontWeight: FontWeight.bold,
        ),

        headlineLarge: baseTextTheme.headlineLarge?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 36,
          fontWeight: FontWeight.w800,
        ),
        headlineMedium: baseTextTheme.headlineMedium?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 32,
          fontWeight: FontWeight.w800,
        ),
        headlineSmall: baseTextTheme.headlineSmall?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 28,
          fontWeight: FontWeight.w800,
        ),

        titleLarge: baseTextTheme.titleLarge?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 24,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
        titleMedium: baseTextTheme.titleMedium?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 22,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
        titleSmall: baseTextTheme.titleSmall?.copyWith(
          fontFamily: 'Neuropol',
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),

        // Body text starting from 16px for exceptional visibility
        bodyLarge: baseTextTheme.bodyLarge?.copyWith(fontSize: 20),
        bodyMedium: baseTextTheme.bodyMedium?.copyWith(fontSize: 18),
        bodySmall: baseTextTheme.bodySmall?.copyWith(fontSize: 16),

        labelLarge: baseTextTheme.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
        labelMedium: baseTextTheme.labelMedium?.copyWith(fontSize: 16),
        labelSmall: baseTextTheme.labelSmall?.copyWith(
          fontSize: 14,
          letterSpacing: 1.1,
        ),
      ),
      scaffoldBackgroundColor: colorScheme.surface,
      scrollbarTheme: AppScrollbarTheme.build(colorScheme),
      extensions: const <ThemeExtension<dynamic>>[
        GanttThemeColors(
          weekendBg: Color(0xFFE2E8F0),
          alternateRowEven: Color(0xFFF8F8F8),
          alternateRowOdd: Color(0xFFF2F2F2),
          warningSem: Color(0xFFE65100),
          companyClose: Color(0xFFCBD5E1),
        ),
      ],
    );
  }
}

class GanttThemeColors extends ThemeExtension<GanttThemeColors> {
  final Color weekendBg;
  final Color alternateRowEven;
  final Color alternateRowOdd;
  final Color warningSem;
  final Color companyClose;

  const GanttThemeColors({
    required this.weekendBg,
    required this.alternateRowEven,
    required this.alternateRowOdd,
    required this.warningSem,
    required this.companyClose,
  });

  @override
  GanttThemeColors copyWith({
    Color? weekendBg,
    Color? alternateRowEven,
    Color? alternateRowOdd,
    Color? warningSem,
    Color? companyClose,
  }) {
    return GanttThemeColors(
      weekendBg: weekendBg ?? this.weekendBg,
      alternateRowEven: alternateRowEven ?? this.alternateRowEven,
      alternateRowOdd: alternateRowOdd ?? this.alternateRowOdd,
      warningSem: warningSem ?? this.warningSem,
      companyClose: companyClose ?? this.companyClose,
    );
  }

  @override
  GanttThemeColors lerp(ThemeExtension<GanttThemeColors>? other, double t) {
    if (other is! GanttThemeColors) return this;
    return GanttThemeColors(
      weekendBg: Color.lerp(weekendBg, other.weekendBg, t)!,
      alternateRowEven: Color.lerp(
        alternateRowEven,
        other.alternateRowEven,
        t,
      )!,
      alternateRowOdd: Color.lerp(alternateRowOdd, other.alternateRowOdd, t)!,
      warningSem: Color.lerp(warningSem, other.warningSem, t)!,
      companyClose: Color.lerp(companyClose, other.companyClose, t)!,
    );
  }
}

abstract class PlanningColors {
  /// Set di 50 colori scuri ottimizzati per contrasto > 4.5:1 su #FEFEFE.
  /// Da utilizzare per bordi, testi o come background di elementi con testo interno bianco (#FFFFFF).
  static const List<Color> highContrastPalette = [
    // --- CICLO 1: I 10 Saturation Masters (Massimo contrasto con il bianco, tonalità pure) ---
    Color(0xFFB71C1C), // Rosso scuro profondo
    Color(0xFF0D47A1), // Blu Navy elettrico
    Color(0xFF1B5E20), // Verde foresta saturo
    Color(0xFF4A148C), // Viola imperiale scuro
    Color(0xFFE65100), // Arancio bruciato iper-saturo
    Color(0xFF006064), // Teal/Ottanio profondo
    Color(0xFF880E4F), // Magenta scuro / Rubino
    Color(
      0xFFF57F17,
    ), // Ambra scura (Il giallo più chiaro permesso per testo bianco)
    Color(0xFF2E7D32), // Verde smeraldo carico
    Color(0xFF5D4037), // Marrone cioccolato saturo
    // --- CICLO 2: Rotazione HSL intermedia (Saturi ma a bassa luminosità) ---
    Color(0xFFC62828), // Rosso mattone vivo
    Color(0xFF1565C0), // Blu cobalto
    Color(0xFF004D40), // Verde pino scuro
    Color(0xFF6A1B9A), // Melanzana elettrico
    Color(0xFFD84315), // Ruggine / Arancio scuro
    Color(0xFF00838F), // Petrolio vivo scuro
    Color(0xFFAD1457), // Lampone intenso
    Color(0xFFEF6C00), // Mandarino carico
    Color(0xFF37474F), // Grigio ardesia scuro (Neutro ad alto contrasto)
    Color(0xFF4E342E), // Terra di siena bruciata
    // --- CICLO 3: Tonalità "Jewel" (Colori gioiello, ricchi e scuri) ---
    Color(0xFF8E0000), // Sangue scuro
    Color(0xFF002F6C), // Blu notte saturo
    Color(0xFF003300), // Verde tinto scuro
    Color(0xFF311B92), // Indaco profondo
    Color(0xFFBF360C), // Rosso fuoco scuro
    Color(0xFF004349), // Abisso oceanico
    Color(0xFF70003C), // Prugna carico
    Color(0xFF9E9D24), // Oliva acido scuro
    Color(0xFF1B5E20), // Verde cacciatore
    Color(0xFF3E2723), // Caffè espresso
    // --- CICLO 4: Variazioni cromatiche sfasate (Per evitare collisioni) ---
    Color(
      0xFFD32F2F,
    ), // Rosso vivo limite (Massima luminosità per testo bianco)
    Color(0xFF1976D2), // Blu reale
    Color(0xFF388E3C), // Verde prato scuro
    Color(0xFF7B1FA2), // Purple vivido scuro
    Color(0xFFF57C00), // Arancio scuro puro
    Color(0xFF00796B), // Verde giada scuro
    Color(0xFFC2185B), // Fucsia scuro
    Color(0xFFE64A19), // Terracotta saturo
    Color(0xFF558B2F), // Verde militare saturo
    Color(0xFF212121), // Grafite scuro
    // --- CICLO 5: Rifiniture scure (Massima distanza sequenziale dai duplicati) ---
    Color(0xFF990000), // Cremisi scuro
    Color(0xFF0A369D), // Blu oltremare profondo
    Color(0xFF005A36), // Verde veronese scuro
    Color(0xFF512E5F), // Porpora scuro
    Color(0xFFC34A00), // Zucca scuro
    Color(0xFF005452), // Lichene scuro
    Color(0xFF900C3F), // Amaranto scuro
    Color(0xFFB58900), // Oro vecchio / Senape scuro
    Color(0xFF43A047), // Verde foglia (Variazione scura)
    Color(0xFF1A237E), // Blu scuro elettrico
  ];
}
