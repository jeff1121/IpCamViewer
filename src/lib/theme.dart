import 'package:flutter/material.dart';

/// Argon Design System palette (Creative Tim, docs/argon-pro-flutter-v1.0.1),
/// ported as tokens. Components read these through [Theme], never directly,
/// except for brand marks.
abstract final class Argon {
  static const primary = Color(0xFF5E72E4);
  static const indigo = Color(0xFF825EE4);
  static const initial = Color(0xFF172B4D);
  static const text = Color(0xFF32325D);
  static const header = Color(0xFF525F7F);
  static const border = Color(0xFFCAD1D7);
  static const screen = Color(0xFFF8F9FE);
  static const success = Color(0xFF2DCE89);
  static const warning = Color(0xFFFB6340);
  static const error = Color(0xFFF5365C);

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primary, indigo],
  );
}

/// Colors with no Material role: the video wall and stream status.
@immutable
class ViewerTokens extends ThemeExtension<ViewerTokens> {
  const ViewerTokens({
    required this.wall,
    required this.tile,
    required this.live,
    required this.connecting,
    required this.offline,
  });

  final Color wall, tile, live, connecting, offline;

  @override
  ViewerTokens copyWith({
    Color? wall,
    Color? tile,
    Color? live,
    Color? connecting,
    Color? offline,
  }) => ViewerTokens(
    wall: wall ?? this.wall,
    tile: tile ?? this.tile,
    live: live ?? this.live,
    connecting: connecting ?? this.connecting,
    offline: offline ?? this.offline,
  );

  @override
  ViewerTokens lerp(ViewerTokens? other, double t) => other == null
      ? this
      : ViewerTokens(
          wall: Color.lerp(wall, other.wall, t)!,
          tile: Color.lerp(tile, other.tile, t)!,
          live: Color.lerp(live, other.live, t)!,
          connecting: Color.lerp(connecting, other.connecting, t)!,
          offline: Color.lerp(offline, other.offline, t)!,
        );
}

extension ViewerTheme on BuildContext {
  ViewerTokens get tokens => Theme.of(this).extension<ViewerTokens>()!;
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  Color pick(int light, int night) => Color(dark ? night : light);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: Argon.primary,
        brightness: brightness,
      ).copyWith(
        // #5E72E4 is the brand; one step darker keeps white labels at AA.
        primary: pick(0xFF4F63D9, 0xFF8D9BF0),
        onPrimary: dark ? Argon.initial : Colors.white,
        primaryContainer: pick(0xFFE9ECFC, 0xFF26386B),
        onPrimaryContainer: pick(0xFF2A3BA8, 0xFFDDE2FF),
        surface: pick(0xFFFFFFFF, 0xFF13223D),
        onSurface: dark ? const Color(0xFFF1F3F9) : Argon.text,
        onSurfaceVariant: dark ? const Color(0xFFB4BED3) : Argon.header,
        surfaceContainerLowest: pick(0xFFFFFFFF, 0xFF0E1A30),
        surfaceContainerLow: pick(0xFFF8F9FE, 0xFF13223D),
        surfaceContainer: pick(0xFFF4F5FB, 0xFF172B4D),
        surfaceContainerHigh: pick(0xFFEEF0F8, 0xFF1D3358),
        surfaceContainerHighest: pick(0xFFE9ECF5, 0xFF233B64),
        outline: pick(0xFF7D8BA3, 0xFF5A6E9C),
        outlineVariant: pick(0xFFE3E7EF, 0xFF243A63),
        error: pick(0xFFD92550, 0xFFFF7A95),
        onError: dark ? Argon.initial : Colors.white,
        errorContainer: pick(0xFFFDE8ED, 0xFF4A1A2A),
        onErrorContainer: pick(0xFF8A1033, 0xFFFFD9E0),
        shadow: Argon.initial,
      );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'OpenSans',
    fontFamilyFallback: const ['PingFang TC', 'Heiti TC'],
    scaffoldBackgroundColor: pick(0xFFF8F9FE, 0xFF0B1528),
    visualDensity: VisualDensity.standard,
  );
  final text = base.textTheme;
  const radius = BorderRadius.all(Radius.circular(8));
  const shape = RoundedRectangleBorder(borderRadius: radius);
  // Component text styles replace, not merge, so they must carry the family.
  final label = text.labelLarge!.copyWith(
    fontWeight: FontWeight.w600,
    fontSize: 14,
  );
  OutlineInputBorder line(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
      );

  return base.copyWith(
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 20,
        letterSpacing: -0.2,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      labelSmall: text.labelSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
      ),
    ),
    extensions: [
      ViewerTokens(
        wall: pick(0xFF0F1B33, 0xFF070E1B),
        tile: pick(0xFF172B4D, 0xFF12203B),
        live: Argon.success,
        connecting: Argon.warning,
        offline: Argon.error,
      ),
    ],
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: shape,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: shape,
        side: BorderSide(color: scheme.outline),
        foregroundColor: scheme.onSurface,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: shape,
        textStyle: label,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        shape: shape,
        foregroundColor: scheme.onSurfaceVariant,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: shape,
        side: BorderSide(color: scheme.outline),
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurfaceVariant,
        selectedBackgroundColor: scheme.primaryContainer,
        selectedForegroundColor: scheme.onPrimaryContainer,
        textStyle: label.copyWith(fontSize: 13),
        visualDensity: const VisualDensity(horizontal: -1, vertical: -2),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      floatingLabelStyle: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: TextStyle(color: pick(0xFF6B7A90, 0xFF8C99B5)),
      prefixIconColor: scheme.onSurfaceVariant,
      border: line(scheme.outline),
      enabledBorder: line(scheme.outline),
      focusedBorder: line(scheme.primary, 2),
      errorBorder: line(scheme.error),
      focusedErrorBorder: line(scheme.error, 2),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: Argon.initial.withValues(alpha: 0.35),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      barrierColor: Argon.initial.withValues(alpha: 0.55),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: shape,
      side: BorderSide(color: scheme.outline),
      backgroundColor: scheme.surface,
      selectedColor: scheme.primaryContainer,
      labelStyle: text.bodyMedium?.copyWith(
        color: scheme.onSurface,
        fontSize: 13,
      ),
      showCheckmark: false,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 400),
      decoration: const BoxDecoration(
        color: Argon.initial,
        borderRadius: radius,
      ),
      textStyle: text.bodySmall?.copyWith(color: Colors.white, fontSize: 12),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Argon.initial,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      shape: shape,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.primaryContainer,
    ),
  );
}
