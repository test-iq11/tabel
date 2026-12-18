import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/design_style.dart';
import '../../core/studio_widgets.dart';
import '../../core/interface_settings.dart';
import '../../core/studio_settings.dart';
import '../../core/ui_helpers.dart';
import '../../data/database_service.dart';
import '../../services/file_save_service.dart';
import 'design_studio.dart';

class StudioCustomization extends StatefulWidget {
  const StudioCustomization({super.key});

  @override
  State<StudioCustomization> createState() => _StudioCustomizationState();
}

class _StudioCustomizationState extends State<StudioCustomization> {
  final ui = InterfaceSettings.instance;
  bool? editDark;
  bool busy = false;
  Future<List<Map<String, Object?>>>? subjects;

  void change(VoidCallback action) {
    action();
    ui.save();
  }

  Future<void> transfer({required bool importing}) async {
    setState(() => busy = true);
    try {
      if (importing) {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
          withData: true,
        );
        if (picked == null) return;
        final file = picked.files.single;
        if (file.size > 100000)
          throw const FormatException('ملف الإعدادات كبير جداً');
        final bytes = file.bytes ?? await File(file.path!).readAsBytes();
        final value = jsonDecode(utf8.decode(bytes));
        if (value is! Map || value['light'] is! Map || value['dark'] is! Map) {
          throw const FormatException('اختر ملف إعدادات Studio');
        }
        final studio = StudioSettings.fromMap(value);
        if (value['subjectColors'] is List || value['subjectBorders'] is List) {
          final rows = await DatabaseService.instance.rows('subjects');
          for (final row in rows) {
            final id = row['id'];
            final index = studioSubjectIndex('${row['name']}');
            if (id is! int || index == null) continue;
            for (final (key, target) in [
              ('subjectColors', studio.subjectColors),
              ('subjectBorders', studio.subjectBorders),
            ]) {
              final swatches = value[key];
              if (swatches is! List || swatches.length <= index) continue;
              if (DesignStyle.parseColor(swatches[index]) case final color?) {
                target[id] = color;
              }
            }
          }
        }
        final scale = value['scale'];
        ui.studio = studio;
        ui.dark = value['mode'] == 'dark';
        if (scale is num && scale.isFinite) {
          ui.fontScale = (scale / 100).clamp(.85, 1.4);
        }
        if (value['motion'] case final bool motion) {
          ui.design = ui.design.change('motion', motion);
        }
        editDark = null;
        await ui.save();
        if (mounted) showMessage(context, 'تم استيراد الإعدادات');
      } else {
        final json = const JsonEncoder.withIndent('  ').convert({
          ...ui.studio.toMap(),
          'mode': ui.themeMode.name,
          'scale': (ui.fontScale * 100).round(),
          'motion': ui.design.motion,
        });
        final path = await FileSaveService().saveBytes(
          dialogTitle: 'تصدير إعدادات Studio',
          fileName: 'jadwali-studio.json',
          allowedExtensions: const ['json'],
          bytes: Uint8List.fromList(utf8.encode(json)),
        );
        if (mounted && path != null) showMessage(context, 'تم تصدير الإعدادات');
      }
    } catch (error) {
      if (mounted) showMessage(context, 'تعذر إكمال العملية. $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget colorButton(
    String label,
    Color color,
    ValueChanged<Color> onChanged,
  ) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    onPressed: () async {
      final selected = await pickDesignColor(context, label, color);
      if (mounted && selected != null) change(() => onChanged(selected));
    },
    icon: Icon(Icons.circle, color: color, size: 18),
    label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
  );

  Widget slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$label · ${value.round()}'),
      Slider(
        value: value,
        min: min,
        max: max,
        divisions: (max - min).round(),
        onChanged: (value) => change(() => onChanged(value)),
      ),
    ],
  );

  Widget selector<T>(
    String label,
    T value,
    Map<T, String> choices,
    ValueChanged<T> onChanged,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: DropdownButtonFormField<T>(
      key: ValueKey((label, value)),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final entry in choices.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: (value) {
        if (value != null) change(() => onChanged(value));
      },
    ),
  );

  Widget toggle(String label, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile.adaptive(
        title: Text(label),
        value: value,
        onChanged: (value) => change(() => onChanged(value)),
        contentPadding: EdgeInsets.zero,
      );

  @override
  Widget build(BuildContext context) {
    final studio = ui.studio;
    final atNight = Theme.of(context).brightness == Brightness.dark;
    final editing = editDark ?? atNight;
    final palette = studio.colors(editing);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: EdgeInsets.all(studio.padding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'المظهر والثيم',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, bounds) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, (label, nav, accent, bg, paper))
                          in StudioSettings.presets.indexed)
                        SizedBox(
                          width: (bounds.maxWidth - 8) / 2,
                          child: Material(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => change(
                                () => studio.applyPreset(i, atNight: editing),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 3,
                                      children: [
                                        for (final color in [
                                          nav,
                                          accent,
                                          bg,
                                          paper,
                                        ])
                                          Container(
                                            width: 18,
                                            height: 18,
                                            decoration: BoxDecoration(
                                              color: color,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .outlineVariant,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      label,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ExpansionTile(
          title: const Text('محرر ألوان النهار والليل'),
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('ألوان النهار')),
                  ButtonSegment(value: true, label: Text('ألوان الليل')),
                ],
                selected: {editing},
                onSelectionChanged: (value) =>
                    setState(() => editDark = value.single),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, bounds) {
                const gap = 6.0;
                final columns = bounds.maxWidth >= 560 ? 3 : 2;
                final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final entry in StudioSettings.labels.entries)
                      SizedBox(
                        width: width,
                        height: 42,
                        child: colorButton(
                          entry.value,
                          palette[entry.key]!,
                          (color) => palette[entry.key] = color,
                        ),
                      ),
                  ],
                );
              },
            ),
            TextButton(
              onPressed: () => change(() => studio.resetColors(editing)),
              child: const Text('استعادة ألوان هذا الوضع'),
            ),
          ],
        ),
        ExpansionTile(
          title: const Text('الخطوط والأبعاد'),
          children: [
            selector(
              'الخط',
              studio.font,
              StudioSettings.fonts,
              (value) => studio.font = value,
            ),
            slider(
              'انحناء الحواف',
              studio.radius,
              0,
              30,
              (value) => studio.radius = value,
            ),
            slider(
              'المسافات الداخلية',
              studio.padding,
              8,
              22,
              (value) => studio.padding = value,
            ),
            toggle(
              'ظلال البطاقات',
              studio.shadow,
              (value) => studio.shadow = value,
            ),
          ],
        ),
        ExpansionTile(
          title: const Text('ألوان المواد الدراسية'),
          onExpansionChanged: (open) {
            if (open && subjects == null) {
              setState(
                () => subjects = DatabaseService.instance.rows(
                  'subjects',
                  orderBy: 'name',
                ),
              );
            }
          },
          children: [
            toggle(
              'تمييز المواد بالألوان',
              studio.subjectColor,
              (value) => studio.subjectColor = value,
            ),
            if (subjects != null)
              FutureBuilder(
                future: subjects,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return const Text('تعذر تحميل المواد');
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  if (snapshot.data!.isEmpty)
                    return const Text('أضف المواد من إدارة المدرسة');
                  return Column(
                    children: [
                      for (final row in snapshot.data!)
                        if (row['id'] case final int id)
                          ListTile(
                            title: Text('${row['name']}'),
                            subtitle: Wrap(
                              spacing: 6,
                              children: [
                                colorButton(
                                  'الخلفية',
                                  studio.subjectColors[id] ??
                                      studioSubject(id, '${row['name']}').$2,
                                  (color) => studio.subjectColors[id] = color,
                                ),
                                colorButton(
                                  'الحد',
                                  studio.subjectBorders[id] ??
                                      studioSubject(id, '${row['name']}').$3,
                                  (color) => studio.subjectBorders[id] = color,
                                ),
                              ],
                            ),
                          ),
                    ],
                  );
                },
              ),
            TextButton(
              onPressed: () => change(() {
                studio.subjectColors.clear();
                studio.subjectBorders.clear();
              }),
              child: const Text('استعادة ألوان المواد'),
            ),
          ],
        ),
        ExpansionTile(
          title: const Text('تجربة الاستخدام'),
          children: [
            selector(
              'الشاشة عند التشغيل',
              studio.start,
              StudioSettings.destinations,
              (value) => studio.start = value,
            ),
            toggle('استعادة آخر شاشة', studio.remember, (value) {
              studio.remember = value;
              if (value) studio.lastPage = studio.start;
            }),

            selector('عدد حصص الرئيسية', studio.homeCount, {
              for (var n = 1; n <= 7; n++) n: '$n',
            }, (value) => studio.homeCount = value),
            toggle(
              'إظهار الإحصائيات في الترويسة',
              studio.stats,
              (value) => studio.stats = value,
            ),
            toggle(
              'إظهار رموز المواد',
              studio.icons,
              (value) => studio.icons = value,
            ),
            toggle(
              'إظهار تفاصيل الحصص',
              studio.details,
              (value) => studio.details = value,
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OutlinedButton(
              onPressed: busy ? null : () => transfer(importing: false),
              child: const Text('تصدير الإعدادات'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => transfer(importing: true),
              child: const Text('استيراد الإعدادات'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => change(() {
                      ui.studio = StudioSettings();
                      ui.dark = false;
                      ui.fontScale = 1;
                      ui.design = ui.design.change('motion', true);
                      editDark = null;
                    }),
              child: const Text('استعادة الافتراضي'),
            ),
          ],
        ),
      ],
    );
  }
}
