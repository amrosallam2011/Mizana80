import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-level appearance choices, saved on the phone.
class ThemeSettings {
  ThemeSettings._();

  static const defaultAccent = 0xFF0B1F3A; // deep navy
  static const accents = [
    defaultAccent, 0xFF0F8A66, 0xFF5B6EE1, 0xFF8E44AD,
    0xFFB3261E, 0xFFE67E22, 0xFF607D8B,
  ];

  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);
  static final accent = ValueNotifier<int>(defaultAccent);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final m = prefs.getInt('theme_mode');
    if (m != null && m >= 0 && m < ThemeMode.values.length) {
      mode.value = ThemeMode.values[m];
    }
    final a = prefs.getInt('theme_accent');
    if (a != null && accents.contains(a)) accent.value = a;
  }

  static Future<void> setMode(ThemeMode m) async {
    mode.value = m;
    await (await SharedPreferences.getInstance()).setInt('theme_mode', m.index);
  }

  static Future<void> setAccent(int a) async {
    accent.value = a;
    await (await SharedPreferences.getInstance()).setInt('theme_accent', a);
  }
}
