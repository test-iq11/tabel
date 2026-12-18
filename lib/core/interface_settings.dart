import 'editor_sheet.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'glyphs.dart';
import 'design_style.dart';
import 'jadwali_palettes.dart';
import 'studio_settings.dart';

import 'package:shared_preferences/shared_preferences.dart';

class InterfaceSettings extends ChangeNotifier {
  static final instance = InterfaceSettings();
  bool dark = false, compact = false, collapsed = false, reading = false;
  Map<String, int> softPriorities = {'spacing': 2, 'gaps': 2, 'balance': 2};
  DesignStyle design = const DesignStyle(
    accent: Color(0xff525fe8),
    a: Color(0xff353faa),
    b: Color(0xff9299f9),
    background: Color(0xfff5f7fc),
    radius: 25,
    round: 21,
    shadow: 10,
  );
  bool desktopRail = true;
  StudioSettings studio = StudioSettings();
  String palette = 'indigo';
  List<int> setupCardOrder = [];

  Future<void> reorderSetupCards(List<int> sectionOrder) {
    setupCardOrder = [
      ...setupCardOrder.where((id) => !sectionOrder.contains(id)),
      ...sectionOrder,
    ];
    return save();
  }

  Future<void>? _pendingSave;
  static const defaultFontScale = 1.0;
  double fontScale = defaultFontScale;
  List<int> shortcuts = [7, 5, 8, 6];
  static const allowed = [7, 10, 3, 6, 2, 4, 8, 11, 5, 16, 9, 18, 12];
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    // Do not apply or persist the obsolete decoration on upgraded installs.
    for (final key in [
      'ui_card_skin',
      'ui_card_shape',
      'ui_card_shapes',
      'ui_app_icon',
    ]) {
      if (p.containsKey(key)) await p.remove(key);
    }
    setupCardOrder = (p.getStringList('ui_setup_card_order') ?? [])
        .map(int.tryParse)
        .whereType<int>()
        .toSet()
        .toList();
    for (final key in softPriorities.keys.toList()) {
      softPriorities[key] = (p.getInt('priority_$key') ?? 2).clamp(1, 3);
    }
    try {
      final value = jsonDecode(p.getString('ui_design_v2') ?? '{}');
      design = value is Map ? DesignStyle.fromMap(value) : const DesignStyle();
    } catch (_) {
      design = const DesignStyle();
    }
    final savedPalette = p.getString('ui_palette_v128');
    palette = JadwaliPalettes.palettes.containsKey(savedPalette)
        ? savedPalette!
        : 'indigo';
    // One-time HTML-style migration. Existing saved data and timetable versions
    // are untouched. Palette changes made afterwards are persisted normally.
    if (savedPalette == null) design = _withPalette(design, palette);
    desktopRail = p.getBool('ui_desktop_rail') ?? true;
    final storedScale = p.getDouble('ui_font_scale') ?? defaultFontScale;
    fontScale = storedScale.isFinite
        ? storedScale.clamp(.85, 1.4)
        : defaultFontScale;
    dark = p.getBool('ui_dark') ?? false;
    try {
      final data = jsonDecode(p.getString('ui_studio') ?? '{}');
      studio = data is Map ? StudioSettings.fromMap(data) : StudioSettings();
    } on FormatException {
      studio = StudioSettings();
    }
    compact = p.getBool('ui_compact') ?? false;
    collapsed = p.getBool('ui_collapsed') ?? false;
    final saved = (p.getStringList('ui_shortcuts') ?? [])
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    if (saved.isNotEmpty &&
        saved.length <= 4 &&
        saved.toSet().length == saved.length &&
        saved.every(allowed.contains))
      shortcuts = saved;
    notifyListeners();
  }

  Future<void> save() {
    notifyListeners();
    // Snapshot and serialize writes: rapid slider changes cannot restore an older value.
    return _persist({
      'ui_design_v2': jsonEncode(design.toMap()),
      'ui_palette_v128': palette,
      'ui_desktop_rail': desktopRail,
      'ui_font_scale': fontScale,
      'ui_dark': dark,
      'ui_setup_card_order': setupCardOrder.map((id) => '$id').toList(),
      'ui_studio': jsonEncode(studio.toMap()),
      'ui_compact': compact,
      'ui_collapsed': collapsed,
      'ui_shortcuts': shortcuts.map((i) => '$i').toList(),
      for (final e in softPriorities.entries) 'priority_${e.key}': e.value,
    });
  }

  Future<void> _persist(Map<String, Object> values) {
    Future<void> write() async {
      final p = await SharedPreferences.getInstance();
      for (final e in values.entries) {
        switch (e.value) {
          case bool v:
            await p.setBool(e.key, v);
          case double v:
            await p.setDouble(e.key, v);
          case int v:
            await p.setInt(e.key, v);
          case String v:
            await p.setString(e.key, v);
          case List<String> v:
            await p.setStringList(e.key, v);
        }
      }
    }

    final previous = _pendingSave;
    final writeFuture = previous == null
        ? write()
        : previous.catchError((Object _) {}).then((_) => write());
    late final Future<void> pending;
    pending = writeFuture.whenComplete(() {
      // Release the completed chain. A later batch starts in its own async
      // context instead of retaining a finished batch (or a previous test zone).
      if (identical(_pendingSave, pending)) _pendingSave = null;
    });
    _pendingSave = pending;
    return pending;
  }

  DesignStyle _withPalette(DesignStyle old, String key) {
    final selected =
        JadwaliPalettes.palettes[key] ?? JadwaliPalettes.palettes['indigo']!;
    return DesignStyle.fromMap({
      ...old.toMap(),
      'accent': DesignStyle.hex(selected.$2),
      'a': DesignStyle.hex(Color.lerp(selected.$2, Colors.black, .28)!),
      'b': DesignStyle.hex(selected.$3),
      'background': '#f5f7fc',
      'radius': 25.0,
      'round': 21.0,
      'shadow': 10.0,
    });
  }

  void applyPalette(String choice) {
    if (!JadwaliPalettes.palettes.containsKey(choice)) return;
    palette = choice;
    design = _withPalette(design, choice);
    final brand = choice == 'indigo'
        ? StudioSettings.lightDefaults['nav']!
        : design.accent;
    studio.light.addAll({'nav': brand, 'accent': brand});
    studio.dark.addAll({
      'nav': brand,
      'accent': Color.lerp(brand, Colors.white, .54)!,
    });
    save();
  }

  ThemeMode get themeMode => studio.systemTheme
      ? ThemeMode.system
      : (dark ? ThemeMode.dark : ThemeMode.light);

  void changeTheme(ThemeMode mode) {
    studio.systemTheme = mode == ThemeMode.system;
    dark = mode == ThemeMode.dark;
    save();
  }

  void recordPage(int page) {
    if (!studio.remember || !StudioSettings.destinations.containsKey(page)) {
      return;
    }
    if (studio.lastPage == page) return;
    studio.lastPage = page;
    unawaited(_persist({'ui_studio': jsonEncode(studio.toMap())}));
  }

  void setMotion(bool enabled) {
    design = design.change('motion', enabled);
    save();
  }

  void toggleReading() {
    reading = !reading;
    notifyListeners();
  }

  void stopReading() {
    if (reading) {
      reading = false;
      notifyListeners();
    }
  }
}

const shortcutInfo = <int, (String, String, IconData, int)>{
  16: ('مختبر ماذا لو؟', 'تجربة التغييرات', Icons.science_outlined, 0),
  9: ('النسخ والاعتماد', 'إصدارات الجدول', Icons.history, 1),
  18: ('الحصص اليومية', 'حدود الحصص لكل يوم', Icons.calendar_month, 2),
  12: ('المدرسة وأوقات الدوام', 'أوقات الدوام', Icons.schedule, 3),
  7: ('توزيع الجدول', 'راجع الشروط وابدأ البحث', Glyphs.wandSparkles, 0),
  5: ('إتاحة المعلمين', 'أوقات المنع', Glyphs.calendarCheck2, 1),
  10: ('تقارير المدرسة', 'معاينة، حفظ وطباعة', Icons.description_outlined, 1),
  3: ('الحصص المطلوبة', 'اضبط حصص كل صف', Icons.menu_book_outlined, 2),
  6: ('فحص التعارضات', 'راجع أثر الشروط', Glyphs.shieldCheck, 3),
  2: ('المعلمون', 'النصاب والاختصاص', Icons.people_outline, 0),
  4: ('المواد والقيود', 'شروط واضحة لكل مادة', Icons.settings_outlined, 1),
  8: ('الغياب والبدلاء', 'راجع الحصص المتأثرة', Glyphs.userRoundX, 2),
  11: ('النسخ الاحتياطية', 'حفظ واستعادة البيانات', Icons.backup_outlined, 3),
};
Future<void> customizeHome(BuildContext context) async {
  final settings = InterfaceSettings.instance;
  final draft = [...settings.shortcuts];
  await showEditor<void>(context, 'تخصيص الاختصارات', (ctx, update) {
    void move(int index, int offset) => update(() {
      final item = draft.removeAt(index);
      draft.insert(index + offset, item);
    });
    final ids = [
      ...draft,
      for (final id in [7, 5, 8, 6, 2, 16, 9, 10, 11, 18, 12, 3, 4])
        if (!draft.contains(id)) id,
    ];
    return formStack([
      sheetNote(ctx, 'اختر من اختصار واحد إلى أربعة ورتّبها بالسهمين.'),
      for (final id in ids)
        Builder(
          key: ValueKey('shortcut-option-$id'),
          builder: (_) {
            final item = shortcutInfo[id]!;
            final index = draft.indexOf(id);
            final selected = index >= 0;
            final canSelect = selected || draft.length < 4;
            void toggle() => update(() {
              selected ? draft.remove(id) : draft.add(id);
            });
            final tint = [
              const Color(0xff6255cb),
              const Color(0xff158b7f),
              const Color(0xffcf7328),
              const Color(0xff3281cb),
            ][item.$4];
            return InkWell(
              onTap: canSelect ? toggle : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      padding: const EdgeInsets.all(9),
                      child: Icon(item.$3, color: tint, size: 19),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.$1,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      IconButton(
                        tooltip: 'تقديم البطاقة',
                        onPressed: index == 0 ? null : () => move(index, -1),
                        icon: const Icon(Icons.arrow_upward, size: 16),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        tooltip: 'تأخير البطاقة',
                        onPressed: index == draft.length - 1
                            ? null
                            : () => move(index, 1),
                        icon: const Icon(Icons.arrow_downward, size: 16),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                    Checkbox(
                      value: selected,
                      onChanged: canSelect ? (_) => toggle() : null,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      sheetAction(
        'حفظ الاختصارات (${draft.length}/4)',
        draft.isEmpty
            ? null
            : () {
                settings.shortcuts = [...draft];
                settings.save();
                Navigator.pop(ctx);
              },
        icon: Icons.check,
      ),
    ], gap: 5);
  });
}
