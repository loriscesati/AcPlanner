import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
    );
  }
}

abstract class PlanningColors {
  /// Set di 50 colori scuri ottimizzati per contrasto > 4.5:1 su #FEFEFE.
  /// Da utilizzare per bordi, testi o come background di elementi con testo interno bianco (#FFFFFF).
  static const List<Color> highContrastPalette = [
    // Iterazione 0 (Rosso, Blu, Verde, Viola, Arancio)
    Color(0xFF8B0000),
    Color(0xFF00008B),
    Color(0xFF004D40),
    Color(0xFF4A148C),
    Color(0xFFE65100),

    // Iterazione 1
    Color(0xFF900C3F),
    Color(0xFF0D47A1),
    Color(0xFF1B5E20),
    Color(0xFF311B92),
    Color(0xFFBF360C),

    // Iterazione 2
    Color(0xFF7B241C),
    Color(0xFF01579B),
    Color(0xFF006400),
    Color(0xFF4A235A),
    Color(0xFF3E2723),

    // Iterazione 3
    Color(0xFF943126),
    Color(0xFF154360),
    Color(0xFF0B5345),
    Color(0xFF5B2C6F),
    Color(0xFF4E342E),

    // Iterazione 4
    Color(0xFFC70039),
    Color(0xFF1A5276),
    Color(0xFF145A32),
    Color(0xFF512E5F),
    Color(0xFF8B4513),

    // Iterazione 5
    Color(0xFF581845),
    Color(0xFF1A237E),
    Color(0xFF0E6251),
    Color(0xFF633974),
    Color(0xFF212121),

    // Iterazione 6
    Color(0xFFA52A2A),
    Color(0xFF191970),
    Color(0xFF0E6655),
    Color(0xFF880E4F),
    Color(0xFF263238),

    // Iterazione 7
    Color(0xFF800000),
    Color(0xFF000080),
    Color(0xFF186A3B),
    Color(0xFF6A1B9A),
    Color(0xFF37474F),

    // Iterazione 8
    Color(0xFF641E16),
    Color(0xFF1B4F72),
    Color(0xFF33691E),
    Color(0xFF4527A0),
    Color(0xFF1C2833),

    // Iterazione 9
    Color(0xFF78281F),
    Color(0xFF21618C),
    Color(0xFF1D8348),
    Color(0xFFAD1457),
    Color(0xFF212F3D),
  ];
}
