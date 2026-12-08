import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kPalette = <int>[0xFF009688, 0xFF1E88E5, 0xFF43A047, 0xFF8E24AA, 0xFFFB8C00, 0xFFE53935, 0xFFD81B60, 0xFF6D4C41, 0xFF3949AB, 0xFF455A64];

final themeColor = ValueNotifier<int>(kPalette.first);
final darkMode = ValueNotifier<bool>(false);

Future<void> loadTheme() async {
  final sp = await SharedPreferences.getInstance();
  themeColor.value = sp.getInt('theme_color') ?? kPalette.first;
  darkMode.value = sp.getBool('theme_dark') ?? false;
}

Future<void> setThemeColor(int c) async {
  themeColor.value = c;
  (await SharedPreferences.getInstance()).setInt('theme_color', c);
}

Future<void> setDark(bool d) async {
  darkMode.value = d;
  (await SharedPreferences.getInstance()).setBool('theme_dark', d);
}

ThemeData buildTheme(int color, bool dark) {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const text = TextStyle(fontWeight: FontWeight.bold, fontSize: 15);
  return ThemeData(
    useMaterial3: true,
    colorSchemeSeed: Color(color),
    brightness: dark ? Brightness.dark : Brightness.light,
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: shape, textStyle: text)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: shape, textStyle: text)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(shape: shape),
  );
}
