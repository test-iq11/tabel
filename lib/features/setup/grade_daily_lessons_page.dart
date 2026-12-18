import 'package:flutter/services.dart';

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/studio_cards.dart';
import '../../core/ui_helpers.dart';
import '../../core/editor_navigation_guard.dart';

import '../../data/database_service.dart';
import '../../services/school_timetable_policy.dart';

/// Daily lesson settings are individual to each (grade, school day) pair.
/// They are persisted to SQLite for the grade and inherited by its sections.
/// The numbers are limits, not new subject requirements; changing them never
/// silently rewrites the already approved timetable.
class GradeDailyLessonsPage extends StatefulWidget {
  const GradeDailyLessonsPage({
    required this.onChanged,
    required this.onSchoolTimes,
    this.database,
    this.guard,
    this.saveDayLimits,
    super.key,
  });

  final VoidCallback onChanged;
  final VoidCallback onSchoolTimes;
  final DatabaseService? database;
  final EditorNavigationGuard? guard;
  final Future<void> Function(int gradeId, Map<int, int> values)? saveDayLimits;

  @override
  State<GradeDailyLessonsPage> createState() => _GradeDailyLessonsPageState();
}

class _GradeDailyLessonsPageState extends State<GradeDailyLessonsPage> {
  late Future<List<List<Map<String, Object?>>>> _data;
  bool _saving = false;
  DatabaseService get _db => widget.database ?? DatabaseService.instance;

  @override
  void initState() {
    super.initState();
    widget.guard?.beforeLeave = _leave;
    _revision++;
    _data = _load();
  }

  Future<List<List<Map<String, Object?>>>> _load() async => [
    await _db.gradesDetailed(),
    await _db.rows('school_days', orderBy: 'position'),
    await _db.rows('time_slots', orderBy: 'position'),
  ];

  int _integer(Object? value, {int fallback = 0}) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  bool _sixth(Map<String, Object?> grade) => SchoolTimetablePolicy.isSixthGrade(
    {'grade_name': grade['name'], 'grade_position': grade['position']},
  );

  int _limit(Map<String, Object?> grade, Map<String, Object?> day) {
    final explicit = SchoolTimetablePolicy.configuredDayLimit(
      section: grade,
      day: day,
    );
    if (explicit != null) return explicit;
    if (_sixth(grade) && SchoolTimetablePolicy.isSunday(day)) return 7;
    final ordinary = _integer(grade['max_daily_lessons'], fallback: 6);
    return ordinary.clamp(0, 6).toInt();
  }

  Future<void> _edit(
    Map<String, Object?> grade,
    List<Map<String, Object?>> days,
    int slotsAvailable,
  ) async {
    final values = <int, int>{
      for (final day in days) _integer(day['id']): _limit(grade, day),
    };
    final initial = Map<int, int>.from(values);
    final chosen = await showDialog<Map<int, int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          title: Text('حصص ${grade['name']}'),
          content: SizedBox(
            width: 316,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('حدد عدد الحصص لكل يوم بصورة مستقلة'),
                  const SizedBox(height: 12),
                  for (final day in days)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${day['name']}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          IconButton(
                            key: ValueKey(
                              'decrease-day-${grade['id']}-${day['id']}',
                            ),
                            tooltip: 'تقليل حصص ${day['name']}',
                            onPressed: values[_integer(day['id'])]! > 0
                                ? () => update(
                                    () => values[_integer(day['id'])] =
                                        values[_integer(day['id'])]! - 1,
                                  )
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          SizedBox(
                            width: 30,
                            child: Text(
                              '${values[_integer(day['id'])]}',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            key: ValueKey(
                              'increase-day-${grade['id']}-${day['id']}',
                            ),
                            tooltip: 'زيادة حصص ${day['name']}',
                            onPressed: values[_integer(day['id'])]! < 7
                                ? () => update(
                                    () => values[_integer(day['id'])] =
                                        values[_integer(day['id'])]! + 1,
                                  )
                                : null,
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    'المجموع الأسبوعي الأقصى: '
                    '${values.values.fold<int>(0, (a, b) => a + b)} حصة',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (values.values.any((v) => v > slotsAvailable))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'تنبيه: عدد الفترات الدراسية المفعلة حاليًا '
                        '$slotsAvailable فقط. فعّل الفترات الناقصة من إعدادات المدرسة.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  const Text(
                    'تُطبق الأعداد على جميع شعب هذا الصف. '
                    'لن يُعدل الجدول الحالي تلقائيًا، وقد تحتاج إلى تشغيل الإصلاح.',
                    textAlign: TextAlign.start,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              key: const ValueKey('save-grade-day-limits'),
              onPressed: () =>
                  Navigator.pop(dialogContext, Map<int, int>.from(values)),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen.keys.every((id) => chosen[id] == initial[id])) return;
    setState(() => _saving = true);
    try {
      final writer = widget.saveDayLimits ?? _db.updateGradeDayLimits;
      await writer(_integer(grade['id']), chosen);
      if (!mounted) return;
      widget.onChanged();
      if (!mounted) return;
      setState(() {
        _revision++;
        _data = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تم حفظ حصص الأيام لهذا الصف وجميع شعبه. '
            'راجع التعارضات عند تعديل جدول قائم.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر حفظ حصص الأيام: $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  int _revision = 0;
  final _empty = <(int, int)>{};
  final _draft = <int, Map<int, int>>{};
  @override
  void dispose() {
    if (widget.guard?.beforeLeave == _leave) widget.guard?.beforeLeave = null;
    super.dispose();
  }

  Future<bool> _leave() async {
    if (_saving) return false;
    if (_empty.isNotEmpty) {
      showMessage(context, "أكمل الخانات الفارغة من ٠ إلى ٧.", error: true);
      return false;
    }
    if (_draft.isEmpty) return true;
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديلات غير محفوظة'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('البقاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Text('تجاهل'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 1),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (!mounted || v == null) return false;
    if (v == 0) {
      setState(() {
        _draft.clear();
        _revision++;
      });
      return true;
    }
    return _saveAll();
  }

  Future<bool> _saveAll() async {
    if (_saving) return false;
    if (_empty.isNotEmpty) {
      showMessage(context, "أكمل الخانات الفارغة من ٠ إلى ٧.", error: true);
      return false;
    }
    if (_draft.isEmpty) return true;
    setState(() => _saving = true);
    try {
      await _db.updateGradeWeek(_draft);
      if (!mounted) return true;
      setState(() {
        _draft.clear();
        _revision++;
        _data = _load();
      });
      widget.onChanged();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ الحصص اليومية لجميع الشعب المعدّلة.'),
          ),
        );
      return true;
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر الحفظ: $e')));
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('استعادة حصص الأيام الافتراضية'),
        content: const Text(
          '6 حصص لجميع الصفوف في جميع أيام الدوام، '
          'و7 حصص للسادس يوم الأحد. لن يُمسّ الجدول الموجود.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final db = await _db.database;
      await db.transaction((txn) async {
        final grades = await txn.query('grades');
        final days = await txn.query('school_days');
        for (final grade in grades) {
          final values = <String, int>{
            for (final day in days)
              '${day['id']}':
                  (SchoolTimetablePolicy.isSixthGrade({
                        'grade_name': grade['name'],
                        'grade_position': grade['position'],
                      }) &&
                      SchoolTimetablePolicy.isSunday(day))
                  ? 7
                  : 6,
          };
          final encoded = jsonEncode(values);
          await txn.update(
            'grades',
            {'max_daily_lessons': 6, 'daily_limits_json': encoded},
            where: 'id=?',
            whereArgs: [grade['id']],
          );
          await txn.update(
            'sections',
            {'max_daily_lessons': 6, 'daily_limits_json': encoded},
            where: 'grade_id=?',
            whereArgs: [grade['id']],
          );
        }
        await txn.insert('audit_log', {
          'action': 'استعادة حصص الأيام الافتراضية',
          'entity': 'grades',
          'entity_id': 0,
          'details': '6 حصص يوميًا، والسادس يوم الأحد 7',
          'created_at': DateTime.now().toIso8601String(),
        });
      });
      if (!mounted) return;
      widget.onChanged();
      if (!mounted) return;
      setState(() {
        _revision++;
        _data = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('حُفظت الأعداد الافتراضية لكل يوم وصف.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذرت استعادة الأعداد: $error')),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<List<Map<String, Object?>>>>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return Center(child: Text('تعذر قراءة الصفوف: ${snapshot.error}'));
      if (!snapshot.hasData)
        return const Center(child: CircularProgressIndicator());
      final grades = snapshot.data![0];
      final days = snapshot.data![1]
          .where((day) => _integer(day['is_active'], fallback: 1) == 1)
          .toList();
      final slotsAvailable = snapshot.data![2]
          .where(
            (slot) =>
                slot['kind'] == 'lesson' &&
                _integer(slot['is_available'], fallback: 1) == 1,
          )
          .length;
      final scheme = Theme.of(context).colorScheme;

      final columns = days.length;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      Widget cell(String text, {bool header = false}) => Padding(
        padding: const EdgeInsets.all(4),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: header ? 11 : 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 24, 14, 24),
        children: [
          Text('الحصص اليومية', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 18),
          StudioCard(
            tone: StudioTone.teal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'حدود الحصص لكل يوم',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        'أسبوع الدوام',
                        style: TextStyle(color: scheme.primary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (columns == 0)
                  const Text('اختر أيام الدوام أولًا.')
                else
                  LayoutBuilder(
                    builder: (context, b) {
                      final w = ((b.maxWidth - 56) / columns).clamp(
                        53.0 * scale.clamp(1, 2),
                        126.0,
                      );
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Table(
                          defaultColumnWidth: FixedColumnWidth(w),
                          columnWidths: const {0: FixedColumnWidth(56)},
                          defaultVerticalAlignment:
                              TableCellVerticalAlignment.middle,
                          border: TableBorder.symmetric(
                            inside: BorderSide(color: scheme.outlineVariant),
                          ),
                          children: [
                            TableRow(
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                              ),
                              children: [
                                cell('الصف', header: true),
                                for (final d in days)
                                  SizedBox(
                                    height: 42 * scale,
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: cell(
                                          '${d['name']}',
                                          header: true,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            for (final g in grades)
                              TableRow(
                                children: [
                                  InkWell(
                                    key: ValueKey('tap-grade-daily-${g['id']}'),
                                    onTap: _saving
                                        ? null
                                        : () async {
                                            if (!await _leave() || !mounted)
                                              return;
                                            final refreshed = (await _data)
                                                .first
                                                .where(
                                                  (row) => row['id'] == g['id'],
                                                )
                                                .firstOrNull;
                                            if (mounted && refreshed != null)
                                              await _edit(
                                                refreshed,
                                                days,
                                                slotsAvailable,
                                              );
                                          },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: cell(displayGradeName(g['name'])),
                                    ),
                                  ),
                                  for (final day in days)
                                    Builder(
                                      builder: (context) {
                                        final gid = _integer(g['id']),
                                            did = _integer(day['id']);
                                        final changed = _draft[gid]?[did],
                                            value = changed ?? _limit(g, day);
                                        return Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Material(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            color: changed == null
                                                ? scheme.surfaceContainerLow
                                                : scheme.primaryContainer,
                                            child: Semantics(
                                              label:
                                                  "${g['name']} · ${day['name']}",
                                              child: TextFormField(
                                                key: ValueKey(
                                                  'day-limit-$gid-$did-$_revision',
                                                ),
                                                initialValue: '$value',
                                                enabled: !_saving,
                                                textAlign: TextAlign.center,
                                                keyboardType:
                                                    TextInputType.number,
                                                selectAllOnFocus: true,
                                                decoration:
                                                    const InputDecoration(
                                                      border: InputBorder.none,
                                                      filled: false,
                                                      contentPadding:
                                                          EdgeInsets.symmetric(
                                                            vertical: 10,
                                                          ),
                                                      isDense: true,
                                                    ),
                                                inputFormatters: [
                                                  TextInputFormatter.withFunction((
                                                    old,
                                                    next,
                                                  ) {
                                                    final raw = next.text
                                                        .replaceAllMapped(
                                                          RegExp('[٠-٧]'),
                                                          (m) =>
                                                              '${m[0]!.codeUnitAt(0) - 0x660}',
                                                        );
                                                    return RegExp(r'^[0-7]?$')
                                                            .hasMatch(raw)
                                                        ? next.copyWith(
                                                            text: raw,
                                                          )
                                                        : old;
                                                  }),
                                                ],
                                                onChanged: (text) => setState(
                                                  () {
                                                    final next = int.tryParse(
                                                      text,
                                                    );
                                                    if (next == null) {
                                                      _empty.add((gid, did));
                                                      return;
                                                    }
                                                    _empty.remove((gid, did));
                                                    if (next ==
                                                        _limit(g, day)) {
                                                      _draft[gid]?.remove(did);
                                                      if (_draft[gid]
                                                              ?.isEmpty ==
                                                          true)
                                                        _draft.remove(gid);
                                                    } else {
                                                      (_draft[gid] ??=
                                                              {})[did] =
                                                          next;
                                                    }
                                                  },
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    FilledButton.icon(
                      onPressed: _draft.isEmpty || _saving || _empty.isNotEmpty
                          ? null
                          : _saveAll,
                      icon: const Icon(Icons.check, size: 17),
                      label: const Text('حفظ التغييرات'),
                    ),
                    TextButton(
                      onPressed: widget.onSchoolTimes,
                      child: const Text('أوقات الدوام'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            slotsAvailable < 7
                ? 'يوجد $slotsAvailable فترة مفعّلة فقط. راجع أوقات الدوام عند الحاجة.'
                : 'تُتاح الحصة السابعة فقط للصفوف والأيام التي تحددها هنا.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextButton(
            onPressed: _saving || _draft.isNotEmpty || _empty.isNotEmpty
                ? null
                : _reset,
            child: const Text('استعادة حصص الأيام الافتراضية'),
          ),
        ],
      );
    },
  );
}
