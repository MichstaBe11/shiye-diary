import 'package:flutter/material.dart';

/// 拾页的视觉令牌。
///
/// 设计取自「摊开的一页纸」：米纸底、墨绿字、极细的装订线，朱砂只做落款。
/// 这里只放颜色、排印、形状与组件外观，不放任何业务内容。
class ShiyePalette {
  static const paper = Color(0xfff6f3ea);
  static const surface = Color(0xfffffcf5);
  static const ink = Color(0xff2b4034);
  static const text = Color(0xff202c25);
  static const muted = Color(0xff626b60);
  static const line = Color(0xffe2dccb);
  static const tint = Color(0xffe7ede3);
  static const seal = Color(0xffa94a36);
  static const moss = Color(0xff6f8268);
}

class ShiyeRadius {
  static const double card = 12;
  static const double control = 10;
  static const double chip = 8;
  static const double dialog = 16;
}

/// 标题与日期优先取设备上的中文衬线体，取不到时自然回落到系统字体。
const shiyeSerifFallback = <String>[
  'Noto Serif CJK SC',
  'Source Han Serif SC',
  'Noto Serif SC',
  'serif',
];
const shiyeSerif = TextStyle(fontFamilyFallback: shiyeSerifFallback);

/// 一条装订线。用于页眉与小节之间，替代堆叠的色块。
Widget shiyeRule({double top = 0, double bottom = 0}) => Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: const SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: ShiyePalette.line)),
    );

final ThemeData shiyeTheme = _buildTheme();

ThemeData _buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: ShiyePalette.ink,
    primary: ShiyePalette.ink,
    surface: ShiyePalette.paper,
  ).copyWith(
    primary: ShiyePalette.ink,
    onPrimary: ShiyePalette.surface,
    primaryContainer: ShiyePalette.tint,
    onPrimaryContainer: ShiyePalette.text,
    secondary: ShiyePalette.moss,
    onSecondary: ShiyePalette.surface,
    surface: ShiyePalette.paper,
    onSurface: ShiyePalette.text,
    onSurfaceVariant: ShiyePalette.muted,
    surfaceContainerLowest: ShiyePalette.surface,
    surfaceContainerLow: ShiyePalette.paper,
    surfaceContainer: ShiyePalette.paper,
    surfaceContainerHigh: ShiyePalette.paper,
    surfaceContainerHighest: ShiyePalette.tint,
    outline: ShiyePalette.line,
    outlineVariant: ShiyePalette.line,
    error: ShiyePalette.seal,
    onError: ShiyePalette.surface,
    inverseSurface: ShiyePalette.text,
    inversePrimary: ShiyePalette.paper,
  );

  final text = Typography.material2021(platform: TargetPlatform.android)
      .black
      .apply(bodyColor: ShiyePalette.text, displayColor: ShiyePalette.text)
      .copyWith(
        displayLarge: shiyeSerif.copyWith(
            fontSize: 40, fontWeight: FontWeight.w600, letterSpacing: 1.5),
        headlineMedium: shiyeSerif.copyWith(
            fontSize: 28, fontWeight: FontWeight.w600, height: 1.45),
        titleLarge: shiyeSerif.copyWith(
            fontSize: 21, fontWeight: FontWeight.w600, height: 1.5),
        bodyLarge: const TextStyle(fontSize: 16, height: 1.75),
        bodyMedium: const TextStyle(fontSize: 14, height: 1.7),
        labelLarge: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: .6),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: ShiyePalette.paper,
    canvasColor: ShiyePalette.paper,
    dividerColor: ShiyePalette.line,
    hintColor: ShiyePalette.muted,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: ShiyePalette.paper,
      foregroundColor: ShiyePalette.ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: shiyeSerif.copyWith(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: ShiyePalette.ink,
          letterSpacing: .8),
      iconTheme: const IconThemeData(color: ShiyePalette.ink, size: 22),
      actionsIconTheme: const IconThemeData(color: ShiyePalette.ink, size: 21),
    ),
    cardTheme: CardTheme(
      color: ShiyePalette.surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.card),
          side: const BorderSide(color: ShiyePalette.line)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: ShiyePalette.surface,
      selectedColor: ShiyePalette.ink,
      side: const BorderSide(color: ShiyePalette.line),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.chip)),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      labelStyle: const TextStyle(fontSize: 13, color: ShiyePalette.muted),
      secondaryLabelStyle:
          const TextStyle(fontSize: 13, color: ShiyePalette.surface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ShiyePalette.surface,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: const TextStyle(fontSize: 14, color: ShiyePalette.muted),
      labelStyle: const TextStyle(fontSize: 14, color: ShiyePalette.muted),
      floatingLabelStyle:
          const TextStyle(fontSize: 14, color: ShiyePalette.ink),
      prefixIconColor: ShiyePalette.moss,
      suffixIconColor: ShiyePalette.muted,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.card),
          borderSide: const BorderSide(color: ShiyePalette.line)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.card),
          borderSide: const BorderSide(color: ShiyePalette.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.card),
          borderSide: const BorderSide(color: ShiyePalette.ink, width: 1.2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ShiyePalette.ink,
        foregroundColor: ShiyePalette.surface,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(ShiyeRadius.control))),
        textStyle: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: .5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ShiyePalette.ink,
        elevation: 0,
        side: const BorderSide(color: ShiyePalette.line),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(ShiyeRadius.control))),
        textStyle: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: .5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ShiyePalette.ink,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(ShiyeRadius.control))),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: ShiyePalette.ink,
        iconSize: 22,
        padding: const EdgeInsets.all(8),
        shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(ShiyeRadius.control))),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: ShiyePalette.ink,
      foregroundColor: ShiyePalette.surface,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(ShiyeRadius.control))),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ShiyePalette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 66,
      indicatorColor: ShiyePalette.tint,
      indicatorShape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(ShiyeRadius.control))),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            letterSpacing: .5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w400,
            color: states.contains(WidgetState.selected)
                ? ShiyePalette.ink
                : ShiyePalette.muted,
          )),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ShiyePalette.surface,
      modalBackgroundColor: ShiyePalette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(ShiyeRadius.dialog))),
    ),
    dividerTheme: const DividerThemeData(
        color: ShiyePalette.line, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(
      iconColor: ShiyePalette.moss,
      textColor: ShiyePalette.text,
      titleTextStyle:
          TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      subtitleTextStyle: TextStyle(fontSize: 12, color: ShiyePalette.muted),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ShiyePalette.surface,
      elevation: 2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.control),
          side: const BorderSide(color: ShiyePalette.line)),
      textStyle: const TextStyle(fontSize: 14, color: ShiyePalette.text),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ShiyePalette.text,
      contentTextStyle:
          const TextStyle(fontSize: 14, color: ShiyePalette.paper),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShiyeRadius.control)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ShiyePalette.ink,
      linearTrackColor: ShiyePalette.tint,
      circularTrackColor: ShiyePalette.tint,
    ),
  );
}
