import 'package:flutter/cupertino.dart' show CupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'page_transitions.dart';

/// Corner radii in logical pixels.
class AppRadius {
  AppRadius._();

  static const double chip = 14;
  static const double control = 18;
  static const double card = 24;
  static const double sheet = 32;

  /// The one level 1 surface on a screen.
  static const double hero = 28;
  static const double dialog = 28;
  static const double pill = 999;
}

/// Layout spacing in logical pixels.
///
/// Space shows what belongs together: a line and its description are [s2]
/// apart, two items of one group [tight], and two groups [section]. A heading
/// sits closer to its own content than to the group above it.
class AppSpace {
  AppSpace._();

  /// Between two lines that read as one, such as a name and its unit.
  static const double hair = 2;
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s12 = 48;

  /// Horizontal page margin.
  static const double gutter = 20;

  /// Padding inside a card or a sheet section.
  static const double card = 20;

  /// Gap between a section heading and its content.
  static const double heading = 12;

  /// Gap between two items in one group.
  static const double tight = 16;

  /// Gap between two groups on a page.
  static const double section = 32;

  /// Smallest side of anything that takes a tap.
  static const double target = 48;

  /// Minimum height of a primary control. Larger than [target] because the
  /// primary users have tremor.
  static const double control = 56;

  /// Minimum height of a row in a list.
  static const double row = 64;

  /// Widest a bottom sheet grows.
  static const double sheetMaxWidth = 620;

  /// Widest a dialog grows.
  static const double dialogMaxWidth = 460;

  /// Padding of an item in a popup menu.
  static const EdgeInsets menuItem = EdgeInsets.symmetric(horizontal: 20);
}

/// Widths of an outline in logical pixels.
class AppEdge {
  AppEdge._();

  /// The limit of a control that is not selected.
  static const double control = 1.2;

  /// Every edge that Increase Contrast adds.
  static const double strong = 1.5;

  /// The edge of a selected choice.
  static const double selected = 2;

  /// The ring of keyboard focus.
  static const double focus = 3;
}

/// Durations and the curve of motion in the interface.
///
/// The camera session, the opening of the app, and timers have their own
/// timing. Every animation also stops under Reduce Motion.
class AppMotion {
  AppMotion._();

  /// A control that answers a finger.
  static const Duration press = Duration(milliseconds: 120);

  /// A change of color or of one small part.
  static const Duration quick = Duration(milliseconds: 200);

  /// Something that moves, opens, or takes the place of something else.
  static const Duration standard = Duration(milliseconds: 260);

  /// A change of the whole screen.
  static const Duration slow = Duration(milliseconds: 420);

  static const Curve curve = Curves.easeOutCubic;

  /// Size of a card or a button under a finger.
  static const double pressScale = 0.98;
}

/// The type family of ParkiWell, shared with the website.
const String kAppFontFamily = 'NunitoSans';

TextStyle _text(
  double size,
  FontWeight weight,
  Color color, {
  double? tracking,
  double? height,
}) {
  return TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: tracking,
    height: height,
  );
}

class AppTheme {
  // Contrast ratios in the comments are against `surface` unless stated.
  static const lightColors = AppColors(
    // Interactive tint and filled buttons: 5.2:1, and 4.5:1 at the top of
    // the canvas, its darkest part.
    primary: Color(0xFF2763E6),
    primaryLight: Color(0xFF5A8DFF),
    primaryDark: Color(0xFF1949B8),
    // Teal accent: 4.5:1.
    secondary: Color(0xFF0C8481),
    secondaryLight: Color(0xFF2ECFC0),
    secondaryDark: Color(0xFF0F7876),
    // Label of a tinted button: 6.6:1 on the tint over white.
    primaryTint: Color(0x1F2763E6),
    onPrimaryTint: Color(0xFF1949B8),
    canvasTop: Color(0xFFE6EFFF),
    background: Color(0xFFF3F7FF),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSheet: Color(0xFFFFFFFF),
    surfaceMenu: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFFEBF1FF),
    // 17.9:1.
    textPrimary: Color(0xFF0F172A),
    // 10.4:1.
    textSecondary: Color(0xFF334155),
    // 6.0:1, and 5.6:1 on background.
    textTertiary: Color(0xFF556478),
    textOnPrimary: Color(0xFFFFFFFF),
    // State colors are text-safe: each is at least 4.5:1 on the canvas too.
    success: Color(0xFF047857),
    warning: Color(0xFFAF5109),
    error: Color(0xFFD12424),
    info: Color(0xFF2562EA),
    chartLine: Color(0xFF2763E6),
    divider: Color(0xFFE2E8F0),
    // Control boundary: 3.6:1, and 3.1:1 at the top of the canvas
    // (WCAG 1.4.11).
    border: Color(0xFF7789A6),
    shadow: Color(0x140F172A),
    cardBackground: Color(0xFFFFFFFF),
    navBackground: Color(0xFFF3F7FF),
    // Tab labels sit on glass. These two keep 4.5:1 even when a black
    // image scrolls under the bar.
    navSelected: Color(0xFF1949B8),
    navUnselected: Color(0xFF475569),
    inputBackground: Color(0xFFFFFFFF),
    inputBorder: Color(0xFF7789A6),
    inputFocusBorder: Color(0xFF2763E6),
    hairline: Color(0x0F0F172A),
    symptom: Color(0xFF2763E6),
    medication: Color(0xFF0F7876),
    speech: Color(0xFF2763E6),
    movement: Color(0xFF0F7876),
    glassTint: Color(0xDBFFFFFF),
    glassRim: Color(0xF2FFFFFF),
  );

  static const darkColors = AppColors(
    // Interactive tint and filled buttons. Navy label on it: 6.9:1.
    primary: Color(0xFF6FA4FF),
    primaryLight: Color(0xFF96BEFF),
    primaryDark: Color(0xFF5B93F5),
    secondary: Color(0xFF2ED9D1),
    secondaryLight: Color(0xFF74E8E0),
    secondaryDark: Color(0xFF1C9F9A),
    // Label of a tinted button: 5.6:1 on the tint over a raised card.
    primaryTint: Color(0x3D6FA4FF),
    onPrimaryTint: Color(0xFF96BEFF),
    canvasTop: Color(0xFF0D1830),
    background: Color(0xFF070C17),
    // Dark surfaces separate by tone. Each layer above the page is lighter
    // than the one below it. Tertiary text keeps 6.9:1 on the lightest.
    surface: Color(0xFF141F34),
    surfaceRaised: Color(0xFF192641),
    surfaceSheet: Color(0xFF1A2740),
    surfaceMenu: Color(0xFF1D2B47),
    surfaceVariant: Color(0xFF1D2B47),
    // 15.7:1.
    textPrimary: Color(0xFFF8FAFC),
    // 11.1:1.
    textSecondary: Color(0xFFCBD5E1),
    // 7.9:1.
    textTertiary: Color(0xFFA9B6C9),
    textOnPrimary: Color(0xFF0B1B36),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    error: Color(0xFFF87171),
    info: Color(0xFF60A5FA),
    chartLine: Color(0xFF6FA4FF),
    divider: Color(0xFF2A3956),
    // Control boundary: 4.3:1.
    border: Color(0xFF6C84AA),
    shadow: Color(0x66000000),
    cardBackground: Color(0xFF141F34),
    navBackground: Color(0xFF070C17),
    // The selected tab sits on a lit droplet, so its label is lighter than
    // the other blues.
    navSelected: Color(0xFFC4DAFF),
    navUnselected: Color(0xFFB4C2D8),
    inputBackground: Color(0xFF1A2740),
    inputBorder: Color(0xFF6C84AA),
    inputFocusBorder: Color(0xFF6FA4FF),
    hairline: Color(0x29FFFFFF),
    symptom: Color(0xFF6FA4FF),
    medication: Color(0xFF2ED9D1),
    speech: Color(0xFF6FA4FF),
    movement: Color(0xFF2ED9D1),
    glassTint: Color(0xF2141F34),
    glassRim: Color(0x40FFFFFF),
  );

  /// The colors under Increase Contrast. Secondary text and the edges of
  /// surfaces, rows, and controls become stronger. The hues stay the same.
  static final highContrastLightColors = lightColors._withStrongEdges(
    const Color(0xFF55657F),
  );
  static final highContrastDarkColors = darkColors._withStrongEdges(
    const Color(0xFF9DB1D1),
  );

  static ThemeData lightTheme({bool bold = false}) =>
      _buildTheme(lightColors, Brightness.light, bold: bold);

  static ThemeData darkTheme({bool bold = false}) =>
      _buildTheme(darkColors, Brightness.dark, bold: bold);

  /// The themes for `highContrastTheme` and `highContrastDarkTheme` of the app.
  static ThemeData highContrastLightTheme({bool bold = false}) =>
      _buildTheme(highContrastLightColors, Brightness.light, bold: bold);

  static ThemeData highContrastDarkTheme({bool bold = false}) =>
      _buildTheme(highContrastDarkColors, Brightness.dark, bold: bold);

  /// With [bold] each weight is one step heavier, for the Bold Text setting.
  static ThemeData _buildTheme(
    AppColors colors,
    Brightness brightness, {
    required bool bold,
  }) {
    final isDark = brightness == Brightness.dark;
    final isHighContrast = colors.hairline == colors.border;
    final textTheme = _buildTextTheme(colors, bold: bold);
    TextStyle text(
      double size,
      FontWeight weight,
      Color color, {
      double? tracking,
      double? height,
    }) => _text(
      size,
      bold ? bolder(weight) : weight,
      color,
      tracking: tracking,
      height: height,
    );
    final filledBackground = colors.primary;
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.control)),
    );
    final buttonLabel = TextStyle(
      fontFamily: kAppFontFamily,
      fontSize: 17,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 24, vertical: 14);
    const buttonMinimum = Size(64, AppSpace.control);

    OutlineInputBorder inputBorder(Color color, double width) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return ThemeData(
      useMaterial3: true,
      fontFamily: kAppFontFamily,
      brightness: brightness,
      colorScheme:
          (isDark ? const ColorScheme.dark() : const ColorScheme.light())
              .copyWith(
                primary: colors.primary,
                onPrimary: colors.textOnPrimary,
                primaryContainer: colors.surfaceVariant,
                onPrimaryContainer: colors.textPrimary,
                secondary: colors.secondary,
                onSecondary: colors.textOnPrimary,
                secondaryContainer: colors.surfaceVariant,
                onSecondaryContainer: colors.textPrimary,
                tertiary: colors.info,
                surface: colors.surface,
                onSurface: colors.textPrimary,
                onSurfaceVariant: colors.textSecondary,
                surfaceContainerLowest: colors.surface,
                surfaceContainerLow: colors.surface,
                surfaceContainer: colors.surface,
                surfaceContainerHigh: colors.surface,
                surfaceContainerHighest: colors.surfaceVariant,
                surfaceTint: Colors.transparent,
                error: colors.error,
                onError: isDark ? colors.textOnPrimary : Colors.white,
                outline: colors.border,
                outlineVariant: colors.divider,
                inverseSurface: colors.textPrimary,
                onInverseSurface: colors.background,
                inversePrimary: isDark
                    ? AppTheme.lightColors.primary
                    : AppTheme.darkColors.primary,
                shadow: colors.shadow,
              ),
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      pageTransitionsTheme: appPageTransitions,
      // Ripples read as Android. A plain highlight suits both platforms.
      splashFactory: NoSplash.splashFactory,
      highlightColor: colors.textPrimary.withValues(alpha: 0.06),
      hoverColor: colors.textPrimary.withValues(alpha: 0.04),
      focusColor: colors.primary.withValues(alpha: 0.16),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: colors.primary,
        scaffoldBackgroundColor: colors.background,
        barBackgroundColor: colors.background,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionColor: colors.primary.withValues(alpha: 0.26),
        selectionHandleColor: colors.primary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleTextStyle: text(
          17,
          FontWeight.w600,
          colors.textPrimary,
          tracking: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: colors.hairline),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: filledBackground,
          foregroundColor: colors.textOnPrimary,
          disabledBackgroundColor: colors.surfaceVariant,
          disabledForegroundColor: colors.textTertiary,
          elevation: 0,
          minimumSize: buttonMinimum,
          padding: buttonPadding,
          shape: buttonShape,
          textStyle: buttonLabel,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: filledBackground,
          foregroundColor: colors.textOnPrimary,
          disabledBackgroundColor: colors.surfaceVariant,
          disabledForegroundColor: colors.textTertiary,
          elevation: 0,
          minimumSize: buttonMinimum,
          padding: buttonPadding,
          shape: buttonShape,
          textStyle: buttonLabel,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          backgroundColor: colors.surface,
          minimumSize: buttonMinimum,
          padding: buttonPadding,
          shape: buttonShape,
          side: BorderSide(color: colors.border, width: AppEdge.control),
          textStyle: buttonLabel,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primary,
          minimumSize: const Size.square(AppSpace.target),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: buttonShape,
          textStyle: buttonLabel,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.textPrimary,
          minimumSize: const Size.square(AppSpace.target),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.inputBackground,
        border: inputBorder(colors.inputBorder, AppEdge.control),
        enabledBorder: inputBorder(colors.inputBorder, AppEdge.control),
        focusedBorder: inputBorder(colors.inputFocusBorder, 2),
        errorBorder: inputBorder(colors.error, 1.4),
        focusedErrorBorder: inputBorder(colors.error, 2),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        labelStyle: text(16, FontWeight.w400, colors.textSecondary),
        // A floated label draws at 0.75 of this size, so 18 keeps it at
        // 13.5 pixels.
        floatingLabelStyle: text(18, FontWeight.w600, colors.primary),
        hintStyle: text(17, FontWeight.w400, colors.textTertiary),
        errorStyle: text(14, FontWeight.w500, colors.error, height: 1.3),
        helperStyle: text(14, FontWeight.w400, colors.textTertiary),
        prefixIconColor: colors.textSecondary,
        suffixIconColor: colors.textSecondary,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: filledBackground,
        foregroundColor: colors.textOnPrimary,
        elevation: 2,
        shape: buttonShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceSheet,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.gutter,
          vertical: AppSpace.s6,
        ),
        constraints: const BoxConstraints(
          minWidth: 280,
          maxWidth: AppSpace.dialogMaxWidth,
        ),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
          side: BorderSide(color: colors.hairline),
        ),
        titleTextStyle: text(
          21,
          FontWeight.w700,
          colors.textPrimary,
          tracking: -0.3,
          height: 1.25,
        ),
        contentTextStyle: text(
          16,
          FontWeight.w400,
          colors.textSecondary,
          height: 1.45,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceSheet,
        modalBackgroundColor: colors.surfaceSheet,
        constraints: const BoxConstraints(maxWidth: AppSpace.sheetMaxWidth),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        dragHandleColor: colors.border,
        dragHandleSize: const Size(40, 5),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
          side: isHighContrast
              ? BorderSide(color: colors.border, width: AppEdge.strong)
              : BorderSide.none,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.divider,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? colors.surfaceVariant : colors.textPrimary,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actionTextColor: isDark ? colors.primary : const Color(0xFF96BEFF),
        contentTextStyle: text(
          16,
          FontWeight.w500,
          isDark ? colors.textPrimary : Colors.white,
          height: 1.35,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
      ),
      // Switch.adaptive draws the iOS switch in system green by default.
      // This keeps the on state in the app tint on every platform.
      adaptations: <Adaptation<Object>>[_SwitchAdaptation(colors, isDark)],
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          final track = states.contains(WidgetState.selected)
              ? (isDark ? colors.primaryDark : colors.primary)
              : colors.border;
          // As much as the switch of iOS, which does not read this theme.
          return states.contains(WidgetState.disabled)
              ? track.withValues(alpha: 0.5)
              : track;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.primary,
        linearTrackColor: colors.surfaceVariant,
        circularTrackColor: colors.surfaceVariant,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surface,
        selectedColor: colors.primary.withValues(alpha: 0.14),
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        labelStyle: text(15, FontWeight.w600, colors.textPrimary),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: colors.surface,
        headerForegroundColor: colors.textPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surfaceMenu,
        surfaceTintColor: Colors.transparent,
        // A menu lies over content of its own tone, so its shadow is darker
        // than that of a card.
        elevation: 12,
        shadowColor: isDark ? Colors.black : const Color(0x990F172A),
        menuPadding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(color: isDark ? colors.hairline : colors.divider),
        ),
        textStyle: text(16, FontWeight.w500, colors.textPrimary),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? colors.surfaceVariant : colors.textPrimary,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: text(
          14,
          FontWeight.w500,
          isDark ? colors.textPrimary : Colors.white,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.textSecondary,
        textColor: colors.textPrimary,
        minVerticalPadding: 12,
      ),
      textTheme: textTheme,
    );
  }

  /// The type scale. Page titles and numbers are bold, headings of a section
  /// or a card are semibold, and text is regular. Nunito Sans has a smaller
  /// lowercase than a system face, so the text sizes are at the upper end of
  /// the usual range.
  static TextTheme _buildTextTheme(AppColors colors, {required bool bold}) {
    final ink = colors.textPrimary;
    TextStyle text(
      double size,
      FontWeight weight,
      Color color, {
      double? tracking,
      double? height,
    }) => _text(
      size,
      bold ? bolder(weight) : weight,
      color,
      tracking: tracking,
      height: height,
    );
    return TextTheme(
      // Numbers that stand alone.
      displayLarge: text(
        56,
        FontWeight.w800,
        ink,
        tracking: -1.4,
        height: 1.08,
      ),
      displayMedium: text(44, FontWeight.w800, ink, tracking: -1, height: 1.1),
      displaySmall: text(
        34,
        FontWeight.w700,
        ink,
        tracking: -0.6,
        height: 1.14,
      ),
      // The title of a tab, a screen, and a sheet or a dialog.
      headlineLarge: text(
        30,
        FontWeight.w800,
        ink,
        tracking: -0.5,
        height: 1.2,
      ),
      headlineMedium: text(
        27,
        FontWeight.w700,
        ink,
        tracking: -0.4,
        height: 1.22,
      ),
      headlineSmall: text(
        23,
        FontWeight.w700,
        ink,
        tracking: -0.3,
        height: 1.26,
      ),
      // The heading of a section, a card, and a row.
      titleLarge: text(20, FontWeight.w700, ink, tracking: -0.2, height: 1.3),
      titleMedium: text(
        18,
        FontWeight.w600,
        ink,
        tracking: -0.15,
        height: 1.32,
      ),
      titleSmall: text(
        16.5,
        FontWeight.w600,
        ink,
        tracking: -0.05,
        height: 1.35,
      ),
      // Text, supporting text, and metadata.
      bodyLarge: text(17, FontWeight.w400, ink, height: 1.45),
      bodyMedium: text(16, FontWeight.w400, colors.textSecondary, height: 1.45),
      bodySmall: text(14.5, FontWeight.w400, colors.textTertiary, height: 1.4),
      // Buttons, small labels, and tags.
      labelLarge: text(17, FontWeight.w700, ink),
      labelMedium: text(15, FontWeight.w600, colors.textSecondary),
      labelSmall: text(13.5, FontWeight.w600, colors.textTertiary),
    );
  }
}

/// [weight], one step heavier. The lightest text gains two, because a step from
/// regular to medium does not show in Nunito Sans.
FontWeight bolder(FontWeight weight) => switch (weight.value) {
  < 600 => FontWeight.w600,
  600 => FontWeight.w700,
  _ => FontWeight.w800,
};

class _SwitchAdaptation extends Adaptation<SwitchThemeData> {
  final AppColors colors;
  final bool isDark;

  const _SwitchAdaptation(this.colors, this.isDark);

  @override
  SwitchThemeData adapt(ThemeData theme, SwitchThemeData defaultValue) {
    switch (theme.platform) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return SwitchThemeData(
          thumbColor: WidgetStateProperty.all(Colors.white),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (isDark ? colors.primaryDark : colors.primary)
                // The gray of the system measures 1.2:1 on white.
                : colors.border,
          ),
        );
      default:
        return defaultValue;
    }
  }
}

class AppColors {
  /// Interactive tint: links, selected controls, focus.
  final Color primary;
  final Color primaryLight;

  final Color primaryDark;

  /// Teal accent. Never the only signal for a state.
  final Color secondary;
  final Color secondaryLight;
  final Color secondaryDark;

  /// Fill and label of a tinted button, one step below a filled one.
  final Color primaryTint;
  final Color onPrimaryTint;

  /// Page canvas, and its color at the top of the screen.
  final Color background;
  final Color canvasTop;

  /// Solid surface that carries text.
  final Color surface;

  /// A card that acts, over [surface] in dark mode.
  final Color surfaceRaised;

  /// Ground of a sheet or a dialog.
  final Color surfaceSheet;
  final Color surfaceMenu;
  final Color surfaceVariant;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textOnPrimary;

  final Color success;
  final Color warning;
  final Color error;
  final Color info;

  final Color chartLine;
  final Color divider;

  /// Boundary of a control. At least 3:1 on [surface].
  final Color border;
  final Color shadow;
  final Color cardBackground;

  final Color navBackground;
  final Color navSelected;
  final Color navUnselected;

  final Color inputBackground;
  final Color inputBorder;
  final Color inputFocusBorder;

  /// Decorative edge of a surface. Too faint to mark a control.
  final Color hairline;

  /// Category hues for icons and data series: symptoms and speech share
  /// the blue, medications and movement share the teal. Each one always
  /// appears with a label or an icon.
  final Color symptom;
  final Color medication;
  final Color speech;
  final Color movement;

  /// Fill laid over the blurred backdrop of a glass surface.
  final Color glassTint;

  /// Brightest stop of the rim on a glass surface.
  final Color glassRim;

  const AppColors({
    required this.primary,
    required this.primaryLight,
    required this.primaryDark,
    required this.secondary,
    required this.secondaryLight,
    required this.secondaryDark,
    required this.primaryTint,
    required this.onPrimaryTint,
    required this.canvasTop,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSheet,
    required this.surfaceMenu,
    required this.surfaceVariant,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textOnPrimary,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
    required this.chartLine,
    required this.divider,
    required this.border,
    required this.shadow,
    required this.cardBackground,
    required this.navBackground,
    required this.navSelected,
    required this.navUnselected,
    required this.inputBackground,
    required this.inputBorder,
    required this.inputFocusBorder,
    required this.hairline,
    required this.symptom,
    required this.medication,
    required this.speech,
    required this.movement,
    required this.glassTint,
    required this.glassRim,
  });

  AppColors _withStrongEdges(Color edge) => AppColors(
    primary: primary,
    primaryLight: primaryLight,
    primaryDark: primaryDark,
    secondary: secondary,
    secondaryLight: secondaryLight,
    secondaryDark: secondaryDark,
    primaryTint: primaryTint,
    onPrimaryTint: onPrimaryTint,
    // The canvas is flat, so its contrast is the same everywhere.
    canvasTop: background,
    background: background,
    surface: surface,
    surfaceRaised: surface,
    surfaceSheet: surfaceSheet,
    surfaceMenu: surfaceMenu,
    surfaceVariant: surfaceVariant,
    textPrimary: textPrimary,
    textSecondary: textPrimary,
    textTertiary: textSecondary,
    textOnPrimary: textOnPrimary,
    success: success,
    warning: warning,
    error: error,
    info: info,
    chartLine: chartLine,
    divider: edge,
    border: edge,
    shadow: shadow,
    cardBackground: cardBackground,
    navBackground: navBackground,
    navSelected: navSelected,
    navUnselected: textPrimary,
    inputBackground: inputBackground,
    inputBorder: edge,
    inputFocusBorder: inputFocusBorder,
    hairline: edge,
    symptom: symptom,
    medication: medication,
    speech: speech,
    movement: movement,
    glassTint: surface,
    glassRim: edge,
  );
}

extension AppColorsExtension on BuildContext {
  AppColors get colors {
    final dark = Theme.of(this).brightness == Brightness.dark;
    if (MediaQuery.highContrastOf(this)) {
      return dark
          ? AppTheme.highContrastDarkColors
          : AppTheme.highContrastLightColors;
    }
    return dark ? AppTheme.darkColors : AppTheme.lightColors;
  }

  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;

  /// Fill of a primary button.
  Color get filledButtonColor => colors.primary;
}

extension SolidColorBlend on Color {
  Color blend(Color other, [double amount = 0.5]) {
    return Color.lerp(this, other, amount.clamp(0.0, 1.0))!;
  }
}
