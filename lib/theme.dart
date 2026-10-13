import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/app_scrollbar_theme.dart';

/// ============================================================================
/// APP DESIGN TOKENS (SSOT UI/UX)
/// ============================================================================

/// Colori centralizzati dell'applicazione AcPlanner.
abstract final class AppColors {
  // --- Core Brand (Logo & Identità Primaria) ---
  static const Color primary = Color(0xFFEE0036);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color primaryContainer = Color(0xFFFFD9DE); // Tonalità 90 per sfondi card/chip
  static const Color onPrimaryContainer = Color(0xFF40000A); // Tonalità 10 per contrasto

  // --- Brand Accent 1 (Secondary / Azzurro Cielo) ---
  static const Color secondary = Color(0xFF0288D1); // Cyan/Blue equilibrato
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color secondaryContainer = Color(0xFFC1E8FF);
  static const Color onSecondaryContainer = Color(0xFF001E2E);

  // --- Brand Accent 2 (Tertiary / Verde Prato) ---
  static const Color tertiary = Color(0xFF388E3C); // Verde naturale
  static const Color onTertiary = Color(0xFFFFFFFF);
  static const Color tertiaryContainer = Color(0xFFB8F3B9);
  static const Color onTertiaryContainer = Color(0xFF002105);

  // --- Superfici & Neutri ---
  static const Color surface = Color(0xFFFEFEFE);
  static const Color onSurface = Color(0xFF1A1C1E); // Slate gray scuro antialone
  static const Color surfaceContainerHighest = Color(0xFFE1E2E4);
  static const Color surfaceContainerHigh = Color(0xFFECEEF0);
  static const Color surfaceContainer = Color(0xFFF1F3F5);
  static const Color surfaceContainerLow = Color(0xFFF8F9FA);
  static const Color onSurfaceVariant = Color(0xFF43474E); // Testo secondario, label, icone

  // --- Bordi, Outline & Divisori ---
  static const Color outline = Color(0xFFCBD5E1);
  static const Color outlineVariant = Color(0xFFE2E8F0);
  static const Color borderSubtle = Color(0xFFEEEEEE);
  static const Color borderMedium = Color(0xFFD1D5DB);

  // --- Stati Semantici (Success, Warning, Error, Info) ---
  // Success
  static const Color success = Color(0xFF2E7D32);
  static const Color successLight = Color(0xFFE8F5E9);
  static const Color successHover = Color(0xFF1B5E20);
  static const Color successTeal = Color(0xFF00796B);

  // Warning & Amber
  static const Color warning = Color(0xFFE65100);
  static const Color warningAmber = Color(0xFFFFA000);
  static const Color warningAmberDark = Color(0xFFFF8F00);
  static const Color warningLight = Color(0xFFFFF3E0);
  static const Color warningHover = Color(0xFFEF6C00);

  // Error
  static const Color error = Color(0xFFBA1A1A);
  static const Color errorRed = Color(0xFFD32F2F);
  static const Color errorLight = Color(0xFFFFEBEE);
  static const Color onError = Color(0xFFFFFFFF);

  // Info
  static const Color info = Color(0xFF0288D1);
  static const Color infoBlue = Color(0xFF1976D2);
  static const Color infoLight = Color(0xFFE1F5FE);

  // --- Gantt & Canvas Timeline Specifics ---
  static const Color ganttWeekendBg = Color(0xFFE2E8F0);
  static const Color ganttAlternateRowEven = Color(0xFFF8F8F8);
  static const Color ganttAlternateRowOdd = Color(0xFFF2F2F2);
  static const Color ganttWarningSem = Color(0xFFE65100);
  static const Color ganttCompanyClose = Color(0xFFCBD5E1);
  static const Color ganttCellBorder = Color(0xFFEEEEEE);
  static const Color ganttLockedOverlay = Color(0xFF0F172A);
  static const Color ganttTooltipDark = Color(0xFF1E293B);

  // --- Modal, Overlay & Ombre ---
  static const Color barrierColor = Color(0x66000000); // 40% nero modale
  static const Color shadowSubtle = Color(0x0A000000); // 4% nero
  static const Color shadowMedium = Color(0x14000000); // 8% nero
  static const Color shadowStrong = Color(0x1A000000); // 10% nero
  static const Color transparent = Colors.transparent;
}

/// Spaziature, Padding e Margin centralizzati.
abstract final class AppSpacings {
  // --- Scalari Spacing (dp) ---
  static const double xxxs = 2.0;
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 10.0;
  static const double s = 12.0;
  static const double md = 14.0;
  static const double m = 16.0;
  static const double l = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;
  static const double xxxl = 40.0;
  static const double huge = 48.0;

  // --- EdgeInsets Uniform All ---
  static const EdgeInsets paddingXXS = EdgeInsets.all(xxs);
  static const EdgeInsets paddingXS = EdgeInsets.all(xs);
  static const EdgeInsets paddingSM = EdgeInsets.all(sm);
  static const EdgeInsets paddingS = EdgeInsets.all(s);
  static const EdgeInsets paddingMD = EdgeInsets.all(md);
  static const EdgeInsets paddingM = EdgeInsets.all(m);
  static const EdgeInsets paddingL = EdgeInsets.all(l);
  static const EdgeInsets paddingXL = EdgeInsets.all(xl);
  static const EdgeInsets paddingXXL = EdgeInsets.all(xxl);

  // --- EdgeInsets Simmetrici & Compositi ---
  static const EdgeInsets badge = EdgeInsets.symmetric(horizontal: xs, vertical: xxs); // 8h, 4v
  static const EdgeInsets tag = EdgeInsets.symmetric(horizontal: sm, vertical: xxs); // 10h, 4v
  static const EdgeInsets buttonCompact = EdgeInsets.symmetric(horizontal: s, vertical: 6.0); // 12h, 6v
  static const EdgeInsets pill = EdgeInsets.symmetric(horizontal: md, vertical: xs); // 14h, 8v
  static const EdgeInsets button = EdgeInsets.symmetric(horizontal: m, vertical: sm); // 16h, 10v
  static const EdgeInsets buttonLarge = EdgeInsets.symmetric(horizontal: l, vertical: s); // 20h, 12v
  static const EdgeInsets input = EdgeInsets.symmetric(horizontal: s, vertical: xs); // 12h, 8v
  static const EdgeInsets cardHeader = EdgeInsets.symmetric(horizontal: m, vertical: xs); // 16h, 8v
  static const EdgeInsets cardBody = EdgeInsets.all(m); // 16
  static const EdgeInsets section = EdgeInsets.symmetric(horizontal: m, vertical: s); // 16h, 12v
  static const EdgeInsets dialogContent = EdgeInsets.symmetric(horizontal: xl, vertical: m); // 24h, 16v
  static const EdgeInsets dialogActions = EdgeInsets.symmetric(horizontal: xl, vertical: s); // 24h, 12v
  static const EdgeInsets dialogBody = EdgeInsets.symmetric(horizontal: xxl, vertical: xl); // 32h, 24v
}

/// Raggi di curvatura e bordi arrotondati centralizzati.
abstract final class AppRadii {
  // --- Scalari Raggi (dp) ---
  static const double xxs = 2.0;
  static const double xs = 4.0;
  static const double s = 6.0;
  static const double m = 8.0;
  static const double md = 10.0;
  static const double l = 12.0;
  static const double lg = 14.0;
  static const double xl = 16.0;
  static const double xxl = 20.0;
  static const double dialog = 24.0;
  static const double pill = 999.0;

  // --- BorderRadius Presets ---
  static final BorderRadius radiusXXS = BorderRadius.circular(xxs);
  static final BorderRadius radiusXS = BorderRadius.circular(xs);
  static final BorderRadius radiusS = BorderRadius.circular(s);
  static final BorderRadius radiusM = BorderRadius.circular(m);
  static final BorderRadius radiusMD = BorderRadius.circular(md);
  static final BorderRadius radiusL = BorderRadius.circular(l);
  static final BorderRadius radiusLG = BorderRadius.circular(lg);
  static final BorderRadius radiusXL = BorderRadius.circular(xl);
  static final BorderRadius radiusXXL = BorderRadius.circular(xxl);
  static final BorderRadius radiusDialog = BorderRadius.circular(dialog);
  static final BorderRadius radiusPill = BorderRadius.circular(pill);

  // --- RoundedRectangleBorder Presets ---
  static final RoundedRectangleBorder shapeXS = RoundedRectangleBorder(borderRadius: radiusXS);
  static final RoundedRectangleBorder shapeS = RoundedRectangleBorder(borderRadius: radiusS);
  static final RoundedRectangleBorder shapeM = RoundedRectangleBorder(borderRadius: radiusM);
  static final RoundedRectangleBorder shapeMD = RoundedRectangleBorder(borderRadius: radiusMD);
  static final RoundedRectangleBorder shapeL = RoundedRectangleBorder(borderRadius: radiusL);
  static final RoundedRectangleBorder shapeLG = RoundedRectangleBorder(borderRadius: radiusLG);
  static final RoundedRectangleBorder shapeXL = RoundedRectangleBorder(borderRadius: radiusXL);
  static final RoundedRectangleBorder shapeXXL = RoundedRectangleBorder(borderRadius: radiusXXL);
  static final RoundedRectangleBorder shapeDialog = RoundedRectangleBorder(borderRadius: radiusDialog);
  static final RoundedRectangleBorder shapePill = RoundedRectangleBorder(borderRadius: radiusPill);
}

/// Ombre ed elevazioni visive centralizzate.
abstract final class AppShadows {
  static const List<BoxShadow> subtle = [
    BoxShadow(
      color: AppColors.shadowSubtle,
      blurRadius: 8,
      offset: Offset(0, 2),
    ),
  ];

  static const List<BoxShadow> card = [
    BoxShadow(
      color: AppColors.shadowMedium,
      blurRadius: 12,
      offset: Offset(0, 4),
    ),
  ];

  static const List<BoxShadow> dialog = [
    BoxShadow(
      color: AppColors.shadowStrong,
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];
}

/// Tipografia, scale e stili testuali centralizzati.
abstract final class AppTypography {
  static const String brandFontFamily = 'Neuropol';
  static const String bodyFontFamily = 'Outfit';

  // --- Utility & Micro Text Styles ---
  static const TextStyle overline = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 10,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.0,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
  );

  static const TextStyle labelSmall = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w500,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 14,
    fontWeight: FontWeight.normal,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 16,
    fontWeight: FontWeight.normal,
  );

  static const TextStyle button = TextStyle(
    fontFamily: bodyFontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
  );

  // --- Cifre Tabulari Numeriche ---
  static const TextStyle numeric = TextStyle(
    fontFamily: bodyFontFamily,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  // --- Headings Neuropol Brand ---
  static const TextStyle displayLarge = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 64,
    fontWeight: FontWeight.bold,
  );

  static const TextStyle displayMedium = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 52,
    fontWeight: FontWeight.bold,
  );

  static const TextStyle displaySmall = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 44,
    fontWeight: FontWeight.bold,
  );

  static const TextStyle headlineLarge = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 36,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle headlineSmall = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle titleLarge = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 24,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.5,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 22,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.5,
  );

  static const TextStyle titleSmall = TextStyle(
    fontFamily: brandFontFamily,
    fontSize: 20,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.5,
  );
}

/// ============================================================================
/// APPTHEME & CENTRALIZED THEMEDATA
/// ============================================================================

class AppTheme {
  static const ColorScheme colorScheme = ColorScheme(
    brightness: Brightness.light,

    // Core Brand (Logo)
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primaryContainer,
    onPrimaryContainer: AppColors.onPrimaryContainer,

    // Brand Accent 1 (Secondary: Azzurro Cielo)
    secondary: AppColors.secondary,
    onSecondary: AppColors.onSecondary,
    secondaryContainer: AppColors.secondaryContainer,
    onSecondaryContainer: AppColors.onSecondaryContainer,

    // Brand Accent 2 (Tertiary: Verde Prato)
    tertiary: AppColors.tertiary,
    onTertiary: AppColors.onTertiary,
    tertiaryContainer: AppColors.tertiaryContainer,
    onTertiaryContainer: AppColors.onTertiaryContainer,

    // Superfici (Sfondo logo)
    surface: AppColors.surface,
    onSurface: AppColors.onSurface,
    surfaceContainerHighest: AppColors.surfaceContainerHighest,
    onSurfaceVariant: AppColors.onSurfaceVariant,

    // Stati di Errore
    error: AppColors.error,
    onError: AppColors.onError,

    // Bordi
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
  );

  static ThemeData get lightTheme {
    final baseTextTheme = GoogleFonts.outfitTextTheme(
      ThemeData.light().textTheme,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      textTheme: baseTextTheme.copyWith(
        // Force Neuropol on all headings with ultra-large scale
        displayLarge: baseTextTheme.displayLarge?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 64,
          fontWeight: FontWeight.bold,
        ),
        displayMedium: baseTextTheme.displayMedium?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 52,
          fontWeight: FontWeight.bold,
        ),
        displaySmall: baseTextTheme.displaySmall?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 44,
          fontWeight: FontWeight.bold,
        ),

        headlineLarge: baseTextTheme.headlineLarge?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 36,
          fontWeight: FontWeight.w800,
        ),
        headlineMedium: baseTextTheme.headlineMedium?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 32,
          fontWeight: FontWeight.w800,
        ),
        headlineSmall: baseTextTheme.headlineSmall?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 28,
          fontWeight: FontWeight.w800,
        ),

        titleLarge: baseTextTheme.titleLarge?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
        titleMedium: baseTextTheme.titleMedium?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 22,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
        titleSmall: baseTextTheme.titleSmall?.copyWith(
          fontFamily: AppTypography.brandFontFamily,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),

        // Body text starting from 16px for readability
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
      scrollbarTheme: AppScrollbarTheme.build(colorScheme),

      // Centralized Component Theming
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: AppRadii.shapeL,
        margin: EdgeInsets.zero,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        elevation: 8,
        shape: AppRadii.shapeDialog,
        titleTextStyle: AppTypography.titleLarge.copyWith(color: AppColors.onSurface),
        contentTextStyle: AppTypography.bodyMedium.copyWith(color: AppColors.onSurfaceVariant),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          padding: AppSpacings.button,
          shape: AppRadii.shapeMD,
          textStyle: AppTypography.button,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: AppSpacings.button,
          shape: AppRadii.shapeMD,
          side: const BorderSide(color: AppColors.outline),
          textStyle: AppTypography.button,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: AppSpacings.buttonCompact,
          shape: AppRadii.shapeMD,
          textStyle: AppTypography.button,
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceContainerLow,
        contentPadding: AppSpacings.input,
        border: OutlineInputBorder(
          borderRadius: AppRadii.radiusM,
          borderSide: const BorderSide(color: AppColors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.radiusM,
          borderSide: const BorderSide(color: AppColors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.radiusM,
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadii.radiusM,
          borderSide: const BorderSide(color: AppColors.error),
        ),
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.ganttTooltipDark,
          borderRadius: AppRadii.radiusS,
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        padding: AppSpacings.badge,
      ),

      dividerTheme: const DividerThemeData(
        color: AppColors.outlineVariant,
        thickness: 1,
        space: 1,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surfaceContainerLow,
        shape: AppRadii.shapeM,
        side: const BorderSide(color: AppColors.outlineVariant),
        padding: AppSpacings.tag,
        labelStyle: AppTypography.labelSmall,
      ),

      extensions: const <ThemeExtension<dynamic>>[
        GanttThemeColors(
          weekendBg: AppColors.ganttWeekendBg,
          alternateRowEven: AppColors.ganttAlternateRowEven,
          alternateRowOdd: AppColors.ganttAlternateRowOdd,
          warningSem: AppColors.ganttWarningSem,
          companyClose: AppColors.ganttCompanyClose,
        ),
      ],
    );
  }
}

/// ============================================================================
/// EXTENSIONS & PALETTES CANONICHE
/// ============================================================================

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
