import 'package:flutter/material.dart';

import 'design_style.dart';

/// Preferences for the Studio layout. Subject overrides use database IDs.
class StudioSettings {
  static const labels = {
    'nav': 'شريط التنقل',
    'accent': 'اللون البارز',
    'bg': 'خلفية التطبيق',
    'paper': 'خلفية البطاقات',
    'fg': 'النص',
    'mut': 'النص الثانوي',
    'line': 'الفواصل',
    'progress': 'مؤشر التوزيع',
    'section': 'بطاقة الشعبة',
  };
  static const lightDefaults = {
    'nav': Color(0xff5146d9),
    'accent': Color(0xff5146d9),
    'bg': Color(0xfff5f6fb),
    'paper': Color(0xffffffff),
    'fg': Color(0xff1b2142),
    'mut': Color(0xff68718c),
    'line': Color(0xffe9eaf3),
    'progress': Color(0xff5146d9),
    'section': Color(0xffefedff),
  };
  static const darkDefaults = {
    'nav': Color(0xff5146d9),
    'accent': Color(0xffb3b0fa),
    'bg': Color(0xff111423),
    'paper': Color(0xff1b2034),
    'fg': Color(0xfff6f6ff),
    'mut': Color(0xffb9bfd6),
    'line': Color(0xff303751),
    'progress': Color(0xffada5ff),
    'section': Color(0xff383463),
  };
  static const _previousLight = {
    'nav': Color(0xff202e40),
    'accent': Color(0xffd9f58a),
    'bg': Color(0xfff3f2ed),
    'paper': Color(0xffffffff),
    'fg': Color(0xff202c36),
    'mut': Color(0xff69747a),
    'line': Color(0xffdedfdc),
    'progress': Color(0xff7ca579),
    'section': Color(0xffe6e1fb),
  };
  static const _previousDark = {
    'nav': Color(0xff202e40),
    'accent': Color(0xffd9f58a),
    'bg': Color(0xff171e29),
    'paper': Color(0xff242e3e),
    'fg': Color(0xffedf0f6),
    'mut': Color(0xffaab4c4),
    'line': Color(0xff354153),
    'progress': Color(0xff89b587),
    'section': Color(0xff433d68),
  };
  static const destinations = {
    0: 'الرئيسية',
    1: 'الجدول',
    13: 'إعداد الجدول',
    10: 'التقارير',
    6: 'التدقيق',
  };
  static const fonts = {
    'Alexandria': 'الإسكندرية',
    'JadwaliStudio': 'خط جدولي',
    'Tahoma': 'Tahoma',
    'Arial': 'Arial',
    'sans-serif': 'خط النظام',
    'serif': 'خط كلاسيكي',
  };
  static const presets = [
    (
      'نيلي',
      Color(0xff5146d9),
      Color(0xff5146d9),
      Color(0xfff5f6fb),
      Colors.white,
    ),
    (
      'زمردي',
      Color(0xff07594b),
      Color(0xffa7efc6),
      Color(0xffe9f5ef),
      Colors.white,
    ),
    (
      'أزرق ملكي',
      Color(0xff193c83),
      Color(0xffb7d7ff),
      Color(0xffeef3fd),
      Colors.white,
    ),
    (
      'بنفسجي',
      Color(0xff4e367f),
      Color(0xffe1ccff),
      Color(0xfff5f0fc),
      Colors.white,
    ),
    (
      'رملي',
      Color(0xff594333),
      Color(0xfff4d9a8),
      Color(0xfff5eee3),
      Color(0xfffffdf8),
    ),
    (
      'وردي',
      Color(0xff743c56),
      Color(0xfff8cddd),
      Color(0xfffcf0f4),
      Colors.white,
    ),
    (
      'فحمي',
      Color(0xff242424),
      Color(0xffffce70),
      Color(0xffefefef),
      Colors.white,
    ),
    (
      'فيروزي',
      Color(0xff145f70),
      Color(0xffadf0ec),
      Color(0xffe9f7f7),
      Colors.white,
    ),
  ];

  final light = {...lightDefaults};
  final dark = {...darkDefaults};
  final subjectColors = <int, Color>{};
  final subjectBorders = <int, Color>{};
  bool systemTheme = false, stats = true, icons = true, details = true;
  bool shadow = true, remember = false, subjectColor = true, weekly = false;
  double radius = 22, padding = 16;
  int start = 0, lastPage = 0, homeCount = 3;
  String font = 'Alexandria';

  Map<String, Color> colors(bool atNight) => atNight ? dark : light;

  void resetColors(bool atNight) {
    colors(atNight).addAll(atNight ? darkDefaults : lightDefaults);
  }

  void applyPreset(int index, {required bool atNight}) {
    final (_, nav, accent, bg, paper) = presets[index];
    colors(atNight).addAll({'nav': nav, 'accent': accent});
    if (!atNight) {
      light.addAll({'bg': bg, 'paper': paper, 'fg': const Color(0xff151b23)});
    }
  }

  Map<String, Object> toMap() => {
    'visualVersion': 2,
    'light': light.map((key, value) => MapEntry(key, DesignStyle.hex(value))),
    'dark': dark.map((key, value) => MapEntry(key, DesignStyle.hex(value))),
    'systemTheme': systemTheme,
    'stats': stats,
    'icons': icons,
    'details': details,
    'shadow': shadow,
    'remember': remember,
    'subjectColor': subjectColor,
    'defaultView': weekly ? 'weekly' : 'daily',
    'radius': radius,
    'padding': padding,
    'start': start,
    'lastPage': lastPage,
    'homeCount': homeCount,
    'font': font,
    'subjectColors': subjectColors.map(
      (id, color) => MapEntry('$id', DesignStyle.hex(color)),
    ),
    'subjectBorders': subjectBorders.map(
      (id, color) => MapEntry('$id', DesignStyle.hex(color)),
    ),
  };

  factory StudioSettings.fromMap(Map data) {
    final settings = StudioSettings();
    for (final atNight in [false, true]) {
      final value = data[atNight ? 'dark' : 'light'];
      if (value is! Map) continue;
      for (final key in labels.keys) {
        final color = DesignStyle.parseColor(value[key]);
        final old = atNight ? _previousDark : _previousLight;
        if (data['visualVersion'] == null && color == old[key]) continue;
        if (color != null) settings.colors(atNight)[key] = color;
      }
    }
    bool flag(String key, bool fallback) =>
        data[key] is bool ? data[key] as bool : fallback;
    double number(String key, double fallback, num min, num max) {
      final value = data[key];
      return value is num && value.isFinite
          ? value.clamp(min, max).toDouble()
          : fallback;
    }

    int page(Object? value) {
      if (destinations.containsKey(value)) return value as int;
      return switch (value) {
        'table' => 1,
        'school' => 13,
        'reports' => 10,
        'audit' => 6,
        _ => 0,
      };
    }

    void readSubjects(String key, Map<int, Color> target) {
      final value = data[key];
      if (value is! Map) return;
      for (final entry in value.entries) {
        final id = int.tryParse('${entry.key}');
        final color = DesignStyle.parseColor(entry.value);
        if (id != null && id > 0 && color != null) target[id] = color;
      }
    }

    settings
      ..systemTheme = flag('systemTheme', data['mode'] == 'system')
      ..stats = flag('stats', true)
      ..icons = flag('icons', true)
      ..details = flag('details', true)
      ..shadow = flag('shadow', true)
      ..remember = flag('remember', false)
      ..subjectColor = flag('subjectColor', true)
      ..weekly = data['defaultView'] == 'weekly'
      ..radius = number('radius', 22, 0, 30)
      ..padding = number('padding', 16, 8, 22)
      ..homeCount = number('homeCount', 3, 1, 7).round()
      ..start = page(data['start'])
      ..lastPage = page(data['lastPage']);
    if (fonts.containsKey(data['font'])) settings.font = data['font'] as String;
    if (data['visualVersion'] == null) {
      if (settings.font == 'JadwaliStudio') settings.font = 'Alexandria';
      if (settings.radius == 17) settings.radius = 22;
      if (settings.padding == 14) settings.padding = 16;
    }
    readSubjects('subjectColors', settings.subjectColors);
    readSubjects('subjectBorders', settings.subjectBorders);
    return settings;
  }

  StudioSettings();
}
