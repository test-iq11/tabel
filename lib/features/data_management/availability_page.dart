import 'data_management_page.dart' show editTeacherData;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/glyphs.dart';
import '../../core/studio_widgets.dart';

import '../../core/card_skin.dart';
import '../../core/timetable_ordering.dart';
import '../../core/ui_helpers.dart';
import '../../data/database_service.dart';

typedef _AvailabilityCell = (int dayId, int slotId);

class AvailabilityPage extends StatefulWidget {
  const AvailabilityPage({
    required this.onChanged,
    required this.onEditTeachers,
    this.teacher,
    super.key,
  });
  final VoidCallback onChanged, onEditTeachers;
  final int? teacher;
  @override
  State<AvailabilityPage> createState() => _AvailabilityPageState();
}

class _AvailabilityPageState extends State<AvailabilityPage> {
  late Future<List<dynamic>> _future;
  final _scroll = ScrollController();
  int? _teacherId;
  int? _gradeId;
  int? _subjectId;
  bool _saving = false;
  final _selected = <_AvailabilityCell>{};

  @override
  void initState() {
    super.initState();
    _teacherId = widget.teacher;
    _future = _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _load() => Future.wait([
    DatabaseService.instance.rows('teachers', orderBy: 'id'),
    DatabaseService.instance.rows('school_days', orderBy: 'position'),
    DatabaseService.instance.rows('time_slots', orderBy: 'position'),
    DatabaseService.instance.rows('teacher_availability'),
    DatabaseService.instance.entriesDetailed(),
    DatabaseService.instance.rows('grades', orderBy: 'position'),
    DatabaseService.instance.rows('subjects', orderBy: 'name'),
  ]);

  Future<void> _setAvailability(
    Iterable<_AvailabilityCell> cells,
    bool available,
  ) async {
    final teacher = _teacherId;
    final targets = cells.toSet();
    if (teacher == null || targets.isEmpty) return;
    final grade = _gradeId;
    final subject = _subjectId;
    await _saveAvailability(() async {
      final db = await DatabaseService.instance.database;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final (dayId, slotId) in targets) {
          batch.delete(
            'teacher_availability',
            where:
                'teacher_id=? AND day_id=? AND slot_id=? '
                'AND grade_id IS ? AND subject_id IS ?'
                '${available ? ' AND is_available=0' : ''}',
            whereArgs: [teacher, dayId, slotId, grade, subject],
          );
          if (!available) {
            batch.insert('teacher_availability', {
              'teacher_id': teacher,
              'day_id': dayId,
              'slot_id': slotId,
              'grade_id': grade,
              'subject_id': subject,
              'is_available': 0,
            });
          }
        }
        await batch.commit(noResult: true);
      });
      return available
          ? 'أُزيل منع الاختيار الحالي. أي منع عام يظل سارياً.'
          : 'حُفظ المنع للاختيار الحالي. أعد التوزيع لتطبيقه على الحصص.';
    });
  }

  void _changeScope(VoidCallback change) => setState(() {
    change();
    _selected.clear();
  });

  void _toggleSelection(Iterable<_AvailabilityCell> cells) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      if (cells.every(_selected.contains)) {
        _selected.removeAll(cells);
      } else {
        _selected.addAll(cells);
      }
    });
  }

  Future<void> _clearAvailabilityRestrictions() async {
    if (_saving) return;
    final confirmed = await confirmAction(
      context,
      'إزالة جميع قيود الإتاحة؟',
      'سيُزال المنع في كل الأيام لجميع المعلمين، بما فيه المنع المخصّص لصف أو مادة.',
    );
    if (!mounted || !confirmed) return;
    await _saveAvailability(() async {
      final db = await DatabaseService.instance.database;
      final count = await db.delete(
        'teacher_availability',
        where: 'is_available=?',
        whereArgs: [0],
      );
      return count == 0
          ? 'لا توجد قيود إتاحة لإزالتها.'
          : 'أُزيلت جميع قيود الإتاحة.';
    });
  }

  Future<void> _saveAvailability(Future<String> Function() save) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final message = await save();
      // Await data while keeping the existing grid and its scroll position.
      final refreshed = await _load();
      if (!mounted) return;
      setState(() {
        _future = SynchronousFuture<List<dynamic>>(refreshed);
        _selected.clear();
      });
      widget.onChanged();
      showMessage(context, message);
    } catch (e) {
      if (mounted) showMessage(context, 'تعذر حفظ الإتاحة: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<List<dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return emptyState(
            icon: Icons.error_outline,
            title: 'تعذر تحميل الإتاحة',
            message: '${snapshot.error}',
          );
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        List<Map<String, Object?>> rows(int index) =>
            (snapshot.data![index] as List).cast<Map<String, Object?>>();
        final teachers = rows(0);
        final days = rows(1).where((d) => d['is_active'] == 1).toList();
        final slots =
            rows(2)
                .where((s) => s['kind'] == 'lesson' && s['is_available'] == 1)
                .toList()
              ..sort(TimetableOrdering.compare);
        final availability = rows(3);
        final hasRestrictions = availability.any((r) => r['is_available'] == 0);
        final entries = rows(4);
        final grades = rows(5);
        final subjects = rows(6);
        if (!teachers.any((t) => t['id'] == _teacherId)) {
          _teacherId = teachers.isEmpty ? null : teachers.first['id'] as int;
        }
        if (!grades.any((g) => g['id'] == _gradeId)) _gradeId = null;
        if (!subjects.any((s) => s['id'] == _subjectId)) _subjectId = null;
        if (teachers.isEmpty)
          return emptyState(
            icon: Icons.person_add_alt,
            title: 'أضف المعلمين أولاً',
            message: 'بعد إضافة المعلم يمكنك تحديد أيامه وحصصه المتاحة هنا.',
          );
        bool matchingScope(Map<String, Object?> rule) =>
            (rule['grade_id'] == null || rule['grade_id'] == _gradeId) &&
            (rule['subject_id'] == null || rule['subject_id'] == _subjectId);
        final matching = availability
            .where(
              (r) =>
                  r['teacher_id'] == _teacherId &&
                  r['is_available'] == 0 &&
                  matchingScope(r),
            )
            .toList();
        _AvailabilityCell cellOf(Map<String, Object?> row) =>
            (row['day_id'] as int, row['slot_id'] as int);
        final blocked = matching.map(cellOf).toSet();
        final inherited = matching
            .where(
              (r) => r['grade_id'] != _gradeId || r['subject_id'] != _subjectId,
            )
            .map(cellOf)
            .toSet();
        List<_AvailabilityCell> weekCells(int slotId) => [
          for (final day in days)
            if (!inherited.contains((day['id'] as int, slotId)))
              (day['id'] as int, slotId),
        ];
        List<_AvailabilityCell> dayCells(int dayId) => [
          for (final slot in slots)
            if (!inherited.contains((dayId, slot['id'] as int)))
              (dayId, slot['id'] as int),
        ];
        final colors = Theme.of(context).colorScheme;
        String lessons(Object? day, Object? slot) {
          final titles = entries
              .where(
                (e) =>
                    e['teacher_id'] == _teacherId &&
                    e['day_id'] == day &&
                    e['slot_id'] == slot &&
                    (_gradeId == null ||
                        (e['section_grade_id'] ?? e['grade_id']) == _gradeId) &&
                    (_subjectId == null || e['subject_id'] == _subjectId),
              )
              .map(
                (e) =>
                    '${e['subject_name']} · ${displayGradeName(e['grade_name'])}',
              )
              .join(' / ');
          return titles.isEmpty ? 'لا توجد حصة' : titles;
        }

        Widget selectGroup(
          String label,
          String tooltip,
          List<_AvailabilityCell> cells, {
          String? number,
        }) {
          final selected = cells.isNotEmpty && cells.every(_selected.contains);
          return Semantics(
            selected: selected,
            child: Tooltip(
              message: tooltip,
              child: TextButton(
                key: number == null
                    ? null
                    : ValueKey('availability-column-$number'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: selected ? colors.primary : colors.onSurface,
                ),
                onPressed: _saving || cells.isEmpty
                    ? null
                    : () => _toggleSelection(cells),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    number ?? label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        Widget periodCell(Map<String, Object?> day, Map<String, Object?> slot) {
          final cell = (day['id'] as int, slot['id'] as int);
          final banned = blocked.contains(cell);
          final locked = inherited.contains(cell);
          final selected = _selected.contains(cell);
          final status = locked
              ? 'منع عام'
              : banned
              ? 'غير متاح'
              : 'متاح';
          final text =
              "${day['name']} · ${slot['name']} · $status\n${lessons(cell.$1, cell.$2)}";
          final color = locked
              ? colors.onSurfaceVariant
              : selected
              ? colors.primary
              : banned
              ? colors.error
              : colors.brightness == Brightness.dark
              ? const Color(0xff56d9bb)
              : const Color(0xff008672);
          return Padding(
            padding: const EdgeInsets.all(1.6),
            child: Semantics(
              button: true,
              selected: selected,
              label: text,
              child: Tooltip(
                message: text,
                child: SizedBox(
                  height: 48,
                  child: FilledButton.tonal(
                    key: ValueKey('availability-cell:${cell.$1}:${cell.$2}'),
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      backgroundColor: color.withValues(
                        alpha: selected ? .15 : .085,
                      ),
                      foregroundColor: color,
                      side: selected
                          ? BorderSide(color: color, width: 1.5)
                          : null,
                    ),
                    onPressed: _saving || locked
                        ? null
                        : () => _toggleSelection([cell]),
                    child: Icon(
                      locked
                          ? Glyphs.lockKeyhole
                          : selected
                          ? Icons.check_circle_outline
                          : banned
                          ? Icons.block
                          : Glyphs.check,
                      size: 16,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        Widget selector({
          required String keyName,
          required String label,

          required int? value,
          required List<Map<String, Object?>> options,
          String? allLabel,
          required ValueChanged<int?> changed,
        }) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 7),
            DropdownButtonFormField<int>(
              key: ValueKey('$keyName:${value ?? 0}'),
              initialValue: value ?? (allLabel == null ? null : 0),
              isExpanded: true,
              style: TextStyle(
                fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                fontSize: 12,
                color: colors.onSurface,
              ),
              borderRadius: BorderRadius.circular(18),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: colors.surfaceContainerLow,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              items: [
                if (allLabel != null)
                  DropdownMenuItem(value: 0, child: Text(allLabel)),
                for (final option in options)
                  DropdownMenuItem(
                    value: option['id'] as int,
                    child: Text(
                      keyName == 'availability-grade'
                          ? displayGradeName(option['name'])
                          : '${option['name']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saving ? null : (v) => changed(v == 0 ? null : v),
            ),
          ],
        );
        return Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                key: const PageStorageKey('teacher-availability-scroll'),
                padding: const EdgeInsets.fromLTRB(14, 24, 14, 20),
                children: [
                  const Text(
                    'إتاحة المعلمين',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  JadwaliCard(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          selector(
                            keyName: 'availability-teacher',
                            label: 'المعلم',

                            value: _teacherId,
                            options: teachers,
                            changed: (v) => _changeScope(() => _teacherId = v),
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (context, bounds) {
                              final grade = selector(
                                keyName: 'availability-grade',
                                label: 'الصف',

                                value: _gradeId,
                                options: grades,
                                allLabel: 'جميع الصفوف',
                                changed: (v) =>
                                    _changeScope(() => _gradeId = v),
                              );
                              final subject = selector(
                                keyName: 'availability-subject',
                                label: 'المادة',

                                value: _subjectId,
                                options: subjects,
                                allLabel: 'جميع المواد',
                                changed: (v) =>
                                    _changeScope(() => _subjectId = v),
                              );
                              return bounds.maxWidth >= 250
                                  ? Row(
                                      children: [
                                        Expanded(child: grade),
                                        const SizedBox(width: 12),
                                        Expanded(child: subject),
                                      ],
                                    )
                                  : Column(
                                      children: [
                                        grade,
                                        const SizedBox(height: 12),
                                        subject,
                                      ],
                                    );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  JadwaliCard(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'إتاحة الأسبوع',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.error.withValues(alpha: .09),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Text(
                                    '${studioNumber(blocked.length)} فترة ممنوعة',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.error,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (inherited.isNotEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'الخانات ذات القفل ممنوعة بقاعدة أوسع. افتح جميع الصفوف أو جميع المواد لتعديل تلك القاعدة.',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'اضغط الخانات لتحديدها، أو اضغط اسم اليوم أو رقم الحصة لتحديد صف أو عمود كامل.',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11.5,
                                height: 1.7,
                              ),
                            ),
                          ),
                          LayoutBuilder(
                            builder: (context, bounds) {
                              final minimum = 55.0 + slots.length * 34.0;
                              final width = bounds.maxWidth < minimum
                                  ? minimum
                                  : bounds.maxWidth;
                              return SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: SizedBox(
                                  width: width,
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          const SizedBox(
                                            width: 55,
                                            child: Center(
                                              child: Text(
                                                'اليوم',
                                                style: TextStyle(fontSize: 12),
                                              ),
                                            ),
                                          ),
                                          for (final (idx, slot)
                                              in slots.indexed)
                                            Expanded(
                                              child: selectGroup(
                                                '${slot['name']}',
                                                'تحديد ${slot['name']} طوال الأسبوع',
                                                weekCells(slot['id'] as int),
                                                number: studioNumber(idx + 1),
                                              ),
                                            ),
                                        ],
                                      ),
                                      for (final day in days)
                                        Row(
                                          children: [
                                            SizedBox(
                                              width: 55,
                                              child: selectGroup(
                                                '${day['name']}',
                                                'تحديد فترات يوم ${day['name']}',
                                                dayCells(day['id'] as int),
                                              ),
                                            ),
                                            for (final slot in slots)
                                              Expanded(
                                                child: periodCell(day, slot),
                                              ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final (label, icon, color) in [
                                (
                                  'متاح',
                                  Glyphs.check,
                                  colors.brightness == Brightness.dark
                                      ? const Color(0xff56d9bb)
                                      : const Color(0xff008672),
                                ),
                                ('ممنوع', Icons.block, colors.error),
                                (
                                  'محدد',
                                  Icons.check_circle_outline,
                                  colors.primary,
                                ),
                                (
                                  'منع عام',
                                  Glyphs.lockKeyhole,
                                  colors.onSurfaceVariant,
                                ),
                              ])
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    color: color.withValues(alpha: .09),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(icon, size: 14, color: color),
                                      const SizedBox(width: 4),
                                      Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: color,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          if (_saving) const LinearProgressIndicator(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.manage_accounts_outlined),
                    title: const Text('تعديل اختصاصات المعلم'),
                    subtitle: Text(
                      '${teachers.firstWhere((t) => t['id'] == _teacherId)['name']}',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => editTeacherData(
                      context,
                      subjects,
                      teachers.firstWhere((t) => t['id'] == _teacherId),
                      () {
                        setState(() {
                          _future = _load();
                          _selected.clear();
                        });
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('clear-availability-restrictions'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.error,
                    ),
                    onPressed: hasRestrictions && !_saving
                        ? _clearAvailabilityRestrictions
                        : null,
                    icon: const Icon(Icons.event_available_outlined),
                    label: const Text('إزالة جميع قيود الإتاحة'),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      'اختيار جميع الصفوف وجميع المواد يجعل المنع عاماً للمعلم. المنع العام يظل سارياً عند تخصيص صف أو مادة.',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_selected.isNotEmpty)
              Material(
                color: colors.surfaceContainerHigh,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Center(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${_selected.length} فترة محددة',
                          key: const ValueKey('availability-selection-count'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('availability-block-selected'),
                          onPressed:
                              _saving || _selected.every(blocked.contains)
                              ? null
                              : () => _setAvailability(
                                  _selected.where(
                                    (cell) => !blocked.contains(cell),
                                  ),
                                  false,
                                ),
                          icon: const Icon(Icons.block_outlined),
                          label: const Text('منع المحدد'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('availability-clear-selected'),
                          onPressed: _saving || !_selected.any(blocked.contains)
                              ? null
                              : () => _setAvailability(
                                  _selected.where(blocked.contains),
                                  true,
                                ),
                          icon: const Icon(Icons.event_available_outlined),
                          label: const Text('إزالة منع المحدد'),
                        ),
                        TextButton(
                          key: const ValueKey('availability-reset-selection'),
                          onPressed: _saving
                              ? null
                              : () => setState(_selected.clear),
                          child: const Text('مسح التحديد'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
