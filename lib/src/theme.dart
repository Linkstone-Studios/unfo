import 'package:flutter/material.dart';

import 'models/file_kind.dart';
import 'models/file_node.dart';

/// Paper, ink, and the stamp colors from the Unfo palette.
///
/// Ivory and the three hero inks are sampled from the logo artwork.
/// The rest of the scale follows the Cream, Deep Ocean, Coastal Blue,
/// Sage, Warm Sand, and Destroy Red ramps.
class UnfoColors {
  static const paper = Color(0xFFF7F1E4);
  static const card = Color(0xFFFFFBF5);
  static const ivory = Color(0xFFFBEFD3);
  static const inset = Color(0xFFEFE6D2);
  static const line = Color(0xFFE4D5B8);

  static const ink = Color(0xFF243042);
  static const muted = Color(0xFF405777);
  static const faint = Color(0xFF4F6B92);

  static const red = Color(0xFFCE6159);
  static const sage = Color(0xFF90A366);
  static const coastal = Color(0xFF5C8099);
  static const ocean = Color(0xFF32445D);
  static const manila = Color(0xFFC6A36E);
  static const ochre = Color(0xFFB08958);
  static const clay = Color(0xFFB56B52);
  static const danger = Color(0xFF9E3E36);

  static const bg = paper;
  static const raised = card;
  static const text = ink;
  static const copper = ocean;
}

/// Darker ink of the same hue, for names set on the ivory stamp face.
Color stampInk(Color field) {
  final hsl = HSLColor.fromColor(field);
  final lightness = (hsl.lightness * 0.52).clamp(0.22, 0.34);
  final saturation = (hsl.saturation * 0.85 + 0.05).clamp(0.0, 0.7);
  return hsl.withLightness(lightness).withSaturation(saturation).toColor();
}

Color kindColor(FileKind kind) {
  switch (kind) {
    case FileKind.video:
      return UnfoColors.coastal;
    case FileKind.image:
      return UnfoColors.sage;
    case FileKind.audio:
      return const Color(0xFF405777);
    case FileKind.archive:
      return const Color(0xFF937A58);
    case FileKind.diskImage:
      return const Color(0xFF2C4A5C);
    case FileKind.document:
      return UnfoColors.ochre;
    case FileKind.code:
      return const Color(0xFF5C7344);
    case FileKind.application:
      return UnfoColors.red;
    case FileKind.cache:
      return UnfoColors.clay;
    case FileKind.folder:
      return UnfoColors.manila;
    case FileKind.other:
      return const Color(0xFF7E92A8);
  }
}

Color colorFor(FileNode node) => kindColor(displayKind(node));

ThemeData buildUnfoTheme() {
  const outfit = TextStyle(
    fontFamily: 'Outfit',
    color: UnfoColors.ink,
    fontSize: 13,
    height: 1.35,
  );
  const buttonText = TextStyle(
    fontFamily: 'Outfit',
    fontWeight: FontWeight.w600,
    fontSize: 13,
    letterSpacing: 0.1,
  );
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(4)),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'Outfit',
    scaffoldBackgroundColor: UnfoColors.paper,
    canvasColor: UnfoColors.paper,
    dividerColor: UnfoColors.line,
    splashFactory: InkRipple.splashFactory,
    colorScheme: const ColorScheme.light(
      primary: UnfoColors.ocean,
      onPrimary: UnfoColors.ivory,
      secondary: UnfoColors.red,
      onSecondary: UnfoColors.ivory,
      error: UnfoColors.danger,
      onError: UnfoColors.ivory,
      surface: UnfoColors.paper,
      onSurface: UnfoColors.ink,
      outline: UnfoColors.line,
      surfaceTint: Colors.transparent,
    ),
    textTheme: const TextTheme(
      bodyMedium: outfit,
      bodySmall: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.muted,
        fontSize: 12,
        height: 1.35,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Fraunces',
        color: UnfoColors.ink,
        fontSize: 26,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        height: 1.15,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Fraunces',
        color: UnfoColors.ink,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.2,
      ),
      titleSmall: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.ink,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    iconTheme: const IconThemeData(color: UnfoColors.ink, size: 20),
    dividerTheme: const DividerThemeData(
      color: UnfoColors.line,
      thickness: 1,
      space: 1,
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: UnfoColors.ink,
        borderRadius: BorderRadius.all(Radius.circular(3)),
      ),
      textStyle: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.ivory,
        fontSize: 12,
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: UnfoColors.ink,
      contentTextStyle: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.ivory,
        fontSize: 13,
      ),
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: UnfoColors.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(6)),
        side: BorderSide(color: UnfoColors.line),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Fraunces',
        color: UnfoColors.ink,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.muted,
        fontSize: 13,
        height: 1.4,
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: UnfoColors.card,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(
        fontFamily: 'Outfit',
        color: UnfoColors.ink,
        fontSize: 13,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
        side: BorderSide(color: UnfoColors.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: UnfoColors.ocean,
        textStyle: buttonText,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: shape,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: UnfoColors.ocean,
        foregroundColor: UnfoColors.ivory,
        textStyle: buttonText,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: UnfoColors.ink,
        textStyle: buttonText,
        side: const BorderSide(color: UnfoColors.line),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: shape,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: UnfoColors.ocean,
      selectionColor: UnfoColors.coastal.withValues(alpha: 0.28),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: UnfoColors.red,
      linearTrackColor: UnfoColors.inset,
    ),
    visualDensity: VisualDensity.compact,
  );
}
