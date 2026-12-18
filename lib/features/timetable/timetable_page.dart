import 'schedule_dialog.dart';
import 'distribution_options.dart';
import '../../core/editor_sheet.dart';
import 'minimal_repair_dialog.dart';
import 'weekly_lesson_content.dart';
import '../../services/lesson_swap_service.dart';
import '../../core/timetable_ordering.dart';

import 'dart:convert';
import 'dart:async';

import '../../core/interface_settings.dart';
import '../../core/studio_widgets.dart';
import '../../core/glyphs.dart';

import 'package:flutter/material.dart';

import '../../core/studio_cards.dart';

import 'package:flutter/foundation.dart';

import '../../core/ui_helpers.dart';
import '../../core/preview_widgets.dart';
import '../../data/database_service.dart';

import '../../services/auto_scheduler_service.dart';
import '../../services/conflict_detection_service.dart';
import '../../services/preflight_inspection_service.dart';
import '../../services/teacher_assignment_policy.dart';
import '../../services/teacher_availability_policy.dart';
import '../../services/school_timetable_policy.dart';
import '../../services/constraint_explanation_service.dart';
import '../../services/schedule_comparison_service.dart';
import 'constraint_explanation_dialog.dart';
import 'schedule_comparison_dialog.dart';
import 'schedule_search_dialog.dart';

List<Map<String, Object?>> _schedulerMapList(Object? value) => (value as List)
    .map((row) => Map<String, Object?>.from(row as Map))
    .toList();

int _asInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

class TimetablePage extends StatefulWidget {
  const TimetablePage({
    required this.onChanged,
    this.focusTarget,
    this.searchPage = false,
    this.onReports,
    super.key,
  });
  final VoidCallback onChanged;
  final bool searchPage;
  final VoidCallback? onReports;
  final Map<String, int?>? focusTarget;
  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> {
  Future<Map<String, Object?>>? _future;
  int? _sectionFilter;
  int? _dayFilter;
  int? _teacherFilter;
  String _viewMode = 'section';
  double _cellScale = 1;
  int? _strategy;
  int _seconds = 30;
  String _priority = 'teacher_gaps';
  bool _isGenerating = false;
  bool _changingPin = false;
  bool _swapping = false;
  bool _showSwapInstructions = false;

  void _toggleSwapMode() {
    setState(() {
      _showSwapInstructions = !_showSwapInstructions;
      if (!_showSwapInstructions) _swapFirst = null;
    });
  }

  Map<String, Object?>? _swapFirst;
  Map<String, Object?>? _swapDataSnapshot;
  Object? _swapSourceId;
  Map<Object?, String?> _swapReasons = const {};

  Map<Object?, String?> _reasonsFor(Map<String, Object?> data) {
    final first = _swapFirst;
    if (first == null) return const {};
    if (!identical(data, _swapDataSnapshot) || _swapSourceId != first['id']) {
      _swapDataSnapshot = data;
      _swapSourceId = first['id'];
      _swapReasons = const LessonSwapService().targetReasons(data, first);
    }
    return _swapReasons;
  }

  Future<void> _tapLesson(
    Map<String, Object?> entry,
    Map<String, Object?> data,
  ) async {
    if (_swapping || _changingPin || _isGenerating) return;
    if (_swapFirst == null) {
      if (_asInt(entry['is_locked']) == 1) {
        showMessage(
          context,
          'هذه الحصة مقفلة. استخدم قائمة الحصة أو الضغط المطوّل لفك القفل.',
        );
        return;
      }
      setState(() => _swapFirst = Map.from(entry));
      if (!_reasonsFor(data).values.contains(null)) {
        showMessage(context, 'لا توجد حصص متاحة للتبديل');
      }
      return;
    }
    if (_swapFirst!['id'] == entry['id']) {
      setState(() => _swapFirst = null);
      return;
    }
    final first = _swapFirst!;
    var committed = false;
    Map<String, Object?>? suggested;
    setState(() => _swapping = true);
    try {
      await DatabaseService.instance.swapLessons(
        yearId: _asInt(data['yearId']),
        first: first,
        second: Map.from(entry),
      );
      committed = true;
      final updated = await _loadData();
      if (!mounted) return;
      setState(() {
        _swapFirst = null;
        _future = SynchronousFuture(updated);
      });
      widget.onChanged();
      _flash(entry);
      _offerUndo(
        'تم تبديل حصتي ${first['subject_name']} و${entry['subject_name']}.',
      );
    } catch (error) {
      if (!mounted) return;
      if (committed) {
        setState(_reload);
        _offerUndo(
          'تم حفظ التبديل؛ تعذر تحديث العرض مؤقتاً. حدّث الصفحة إذا لزم.',
        );
        return;
      }
      setState(() => _swapping = false);
      final alternatives = const LessonSwapService().safeAlternatives(
        data,
        first,
      );
      suggested = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.swap_horiz, size: 32),
          title: const Text('هذا التبديل غير متاح'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${error is StateError ? error.message : error}'),
                  const SizedBox(height: 8),
                  const Text(
                    'لم يتغير الجدول. تُنقل المادة ومعلمها معاً، وتُحترم جميع القيود.',
                  ),
                  if (alternatives.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'تبديلات بديلة تم فحصها:',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    for (final candidate in alternatives)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.check_circle_outline),
                        title: Text('${candidate['subject_name'] ?? 'مادة'}'),
                        subtitle: Text(
                          '${candidate['day_name'] ?? ''} · ${candidate['slot_name'] ?? ''}',
                        ),
                        onTap: () => Navigator.pop(ctx, candidate),
                      ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'لا توجد بدائل مباشرة آمنة؛ افتح الإصلاح الذكي لتجربة سلسلة تبديلات.',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('اختيار حصة أخرى'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _swapping = false);
    }
    if (suggested != null && mounted) {
      await _tapLesson(suggested, data);
    }
  }

  Future<void> _openSafeSwapList(Map<String, Object?> data) async {
    final first = _swapFirst;
    if (first == null || _swapping) return;
    final candidates = const LessonSwapService().safeAlternatives(data, first);
    if (!mounted) return;
    final chosen = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بدائل آمنة لتبديل الحصة'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (candidates.isEmpty)
                const Text(
                  'لا يوجد تبديل مباشر آمن. جرّب الإصلاح الذكي لتبديلات متسلسلة.',
                ),
              for (final entry in candidates)
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: Text('${entry['subject_name'] ?? 'مادة'}'),
                  subtitle: Text(
                    '${entry['day_name'] ?? ''} · ${entry['slot_name'] ?? ''}',
                  ),
                  onTap: () => Navigator.pop(ctx, entry),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) await _tapLesson(chosen, data);
  }

  Widget _swapBanner(Map<String, Object?> data) {
    final color = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('touch-swap-banner'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.primaryContainer.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.primary.withValues(alpha: .2)),
      ),
      child: Row(
        children: [
          if (_swapping)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(Icons.swap_horiz, color: color.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _swapping
                      ? 'جارٍ فحص التبديل وحفظه…'
                      : _swapFirst == null
                      ? 'المس الحصة الأولى ثم الثانية للتبديل'
                      : '${_swapFirst!['subject_name']} · ${_swapFirst!['day_name']} · ${_swapFirst!['slot_name']}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                Text(
                  _swapFirst == null
                      ? 'ضغط مطوّل للقفل · زر المعلومات للتفاصيل'
                      : 'البنفسجي للحصة المختارة، والأخضر للحصص المتاحة للتبديل داخل الشعبة.',
                  style: TextStyle(fontSize: 10, color: color.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (_viewMode != 'list' && _swapFirst != null)
            IconButton(
              tooltip: 'تفاصيل الحصة المختارة',
              onPressed: _swapping
                  ? null
                  : () => _openDetails(_swapFirst!, data),
              icon: const Icon(Icons.info_outline),
            ),
          if (_swapFirst != null)
            IconButton(
              key: const ValueKey('safe-swap-alternatives'),
              tooltip: 'عرض تبديلات آمنة',
              onPressed: _swapping ? null : () => _openSafeSwapList(data),
              icon: const Icon(Icons.lightbulb_outline),
            ),
          if (_swapFirst != null)
            TextButton(
              onPressed: _swapping
                  ? null
                  : () => setState(() => _swapFirst = null),
              child: const Text('إلغاء'),
            )
          else
            IconButton(
              tooltip: 'التراجع عن آخر تعديل',
              onPressed:
                  DatabaseService.instance.canUndoManualEdit && !_changingPin
                  ? _undoManualEdit
                  : null,
              icon: const Icon(Icons.undo),
            ),
        ],
      ),
    );
  }

  int? _pinningEntryId;
  String? _detailKey, _flashKey;
  Timer? _flashTimer;
  int? _highlightSectionId;
  int? _highlightDayId;
  int? _highlightSlotId;
  int? _lastFocusToken;

  @override
  void initState() {
    super.initState();
    _applyFocusTarget(widget.focusTarget);
    _reload();
  }

  @override
  void didUpdateWidget(covariant TimetablePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final token = widget.focusTarget?['token'];
    if (token != null && token != _lastFocusToken) {
      _applyFocusTarget(widget.focusTarget);
    }
  }

  void _applyFocusTarget(Map<String, int?>? target) {
    if (target == null) return;
    _lastFocusToken = target['token'];
    _teacherFilter = target['teacherId'];
    _viewMode = _teacherFilter != null ? 'teacher' : 'section';
    _highlightSectionId = target['sectionId'];
    _highlightDayId = target['dayId'];
    _highlightSlotId = target['slotId'];
    if (_highlightSectionId != null) _sectionFilter = _highlightSectionId;
    if (_highlightDayId != null) _dayFilter = _highlightDayId;
  }

  String _entryKey(Map<String, Object?> e) =>
      '${e['section_id']}:${e['day_id']}:${e['slot_id']}';
  void _flash(Map<String, Object?> e) {
    _flashTimer?.cancel();
    setState(() => _flashKey = _entryKey(e));
    _flashTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _flashKey = null);
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  Future<void> _openDetails(
    Map<String, Object?> entry,
    Map<String, Object?> data,
  ) async {
    if (MediaQuery.sizeOf(context).width > 1100 &&
        !InterfaceSettings.instance.reading) {
      setState(() => _detailKey = _entryKey(entry));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(17, 10, 17, 16),
          child: _detailContent(entry, data, onClose: () => Navigator.pop(ctx)),
        ),
      ),
    );
  }

  Widget _detailContent(
    Map<String, Object?> e,
    Map<String, Object?> data, {
    VoidCallback? onClose,
  }) {
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List).cast<Map<String, Object?>>();
    final locked = _asInt(e['is_locked']) == 1;
    final busy = _changingPin || _swapping || _isGenerating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'تفاصيل الحصة',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'إغلاق',
                onPressed: onClose,
                icon: const Icon(Glyphs.x, size: 18),
              ),
          ],
        ),
        const Divider(height: 14),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const StudioIcon(Glyphs.bookOpen, tone: StudioTone.lavender),
          title: Text(
            '${e['subject_name']}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            "${e['teacher_name'] ?? 'غير مسند'} · ${e['grade_name'] ?? ''} ${e['section_name'] ?? ''}",
            style: Theme.of(context).textTheme.bodySmall,
          ),
          trailing: Text(
            "${e['day_name']}\n${e['slot_name']}",
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: Theme.of(context).colorScheme.surfaceContainerLow,
          ),
          child: Row(
            children: [
              const Icon(Glyphs.clock3, size: 17),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  "من ${studioNumber(e['start_time'] ?? '')} إلى ${studioNumber(e['end_time'] ?? '')}",
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        LayoutBuilder(
          builder: (context, bounds) {
            Widget action(
              String id,
              IconData icon,
              String label,
              VoidCallback? run,
            ) => ListTile(
              key: ValueKey(
                id == 'repair'
                    ? 'repair-lesson-${e['id']}'
                    : 'lesson-action-$id',
              ),
              contentPadding: EdgeInsets.zero,
              minTileHeight: 54,
              enabled: run != null,
              leading: StudioIcon(
                icon,
                tone: switch (id) {
                  'move' => StudioTone.teal,
                  'lock' => StudioTone.peach,
                  'constraints' => StudioTone.blue,
                  _ => StudioTone.lavender,
                },
              ),
              title: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              trailing: const Icon(Glyphs.chevronLeft, size: 16),
              subtitle: id == 'swap' || id == 'move'
                  ? Text(
                      id == 'swap'
                          ? 'اختر حصة ثانية من نفس الشعبة'
                          : 'اختر اليوم ورقم الحصة',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  : null,
              onTap: run == null
                  ? null
                  : () {
                      onClose?.call();
                      run();
                    },
            );
            final actions = <Widget>[
              action(
                'swap',
                Icons.swap_horiz,
                'تبديل الحصة',
                locked || busy
                    ? null
                    : () {
                        setState(() {
                          _detailKey = null;
                          _swapFirst = null;
                        });
                        _tapLesson(e, data);
                      },
              ),
              action(
                'move',
                Icons.drive_file_move_outline,
                'نقل الحصة',
                locked || busy ? null : () => _chooseMove(e, data),
              ),
              action(
                'lock',
                locked ? Icons.lock_open : Icons.lock_outline,
                locked ? 'فك قفل الحصة' : 'قفل الحصة',
                busy ? null : () => _togglePin(e),
              ),
              action(
                'constraints',
                Icons.rule_outlined,
                'عرض القيود',
                () => _showLessonConstraints(e, data),
              ),
              action(
                'edit',
                Glyphs.pencilLine,
                'تعديل الحصة',
                locked
                    ? null
                    : () async {
                        await _editCell(
                          rows('sections')
                              .firstWhere((s) => s['id'] == e['section_id']),
                          rows('days')
                              .firstWhere((d) => d['id'] == e['day_id']),
                          rows('slots')
                              .firstWhere((p) => p['id'] == e['slot_id']),
                          e,
                          rows('slots'),
                          rows('entries'),
                          rows('requirements'),
                          rows('subjects'),
                          rows('teachers'),
                          rows('qualifications'),
                          rows('teacherGrades'),
                          rows('teacherSubjectGrades'),
                          rows('days'),
                        );
                      },
              ),
              action(
                'teacher',
                Glyphs.usersRound,
                'جدول المعلم',
                e['teacher_id'] == null
                    ? null
                    : () {
                        setState(() {
                          _teacherFilter = _asInt(e['teacher_id']);
                          _viewMode = 'teacher';
                          _detailKey = null;
                        });
                      },
              ),
              action(
                'repair',
                Glyphs.wandSparkles,
                'معاينة الإصلاح',
                locked || _swapping || _isGenerating
                    ? null
                    : () async {
                        final saved = await showMinimalRepairDialog(
                          context: context,
                          data: data,
                          entry: e,
                        );
                        if (!mounted || !saved) return;
                        setState(() {
                          _swapFirst = null;
                          _reload();
                        });
                        widget.onChanged();
                        showMessage(
                          context,
                          'تم حفظ إصلاح الحصة في نسخة جديدة، وبقيت السابقة محفوظة.',
                        );
                      },
              ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in actions) ...[const Divider(height: 1), item],
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _showLessonConstraints(
    Map<String, Object?> entry,
    Map<String, Object?> data,
  ) async {
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List).cast<Map<String, Object?>>();
    final section = rows('sections')
        .where((row) => row['id'] == entry['section_id'])
        .firstOrNull;
    final gradeId = _asInt(
      section?['grade_id'] ?? entry['section_grade_id'] ?? entry['grade_id'],
    );
    final teacherId = _asInt(entry['teacher_id']);
    final subjectId = _asInt(entry['subject_id']);
    final dayId = _asInt(entry['day_id']);
    final slotId = _asInt(entry['slot_id']);
    final availability = TeacherAvailabilityPolicy(rows('availability'));
    final blocked = rows(
      'subjectBlockedSlots',
    ).any((row) => row['subject_id'] == subjectId && row['slot_id'] == slotId);
    final assignment = TeacherAssignmentPolicy(
      qualifications: rows('qualifications'),
      teacherGrades: rows('teacherGrades'),
      teacherSubjectGrades: rows('teacherSubjectGrades'),
    );

    final slot = rows('slots').where((s) => s['id'] == slotId).firstOrNull;
    final day = rows('days').where((d) => d['id'] == dayId).firstOrNull;
    final within =
        section != null &&
        day != null &&
        day['is_active'] != 0 &&
        slot != null &&
        _isAllowedLessonCell(
          section: section,
          day: day,
          slot: slot,
          allDays: rows('days'),
          allSlots: rows('slots'),
          requirements: rows('requirements'),
        );
    final violation = teacherId == 0
        ? 'الحصة غير مسندة إلى معلم.'
        : assignment.violation(
            teacherId: teacherId,
            subjectId: subjectId,
            gradeId: gradeId,
            teacherName: entry['teacher_name'] as String?,
            subjectName: entry['subject_name'] as String?,
            gradeName: entry['grade_name'] as String?,
          );
    final available =
        teacherId != 0 &&
        availability.isAvailable(
          teacherId: teacherId,
          dayId: dayId,
          slotId: slotId,
          gradeId: gradeId,
          subjectId: subjectId,
        );
    final locked = _asInt(entry['is_locked']) == 1;
    final alternatives = locked
        ? <Map<String, Object?>>[]
        : const LessonSwapService().safeAlternatives(data, entry, limit: 6);
    Widget check(bool ok, String message) => Row(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: ok
              ? const Color(0xffdcf5ed)
              : const Color(0xffffe7ec),
          child: Icon(
            ok ? Icons.check : Icons.close,
            size: 17,
            color: ok ? const Color(0xff007354) : const Color(0xffb32645),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 14))),
      ],
    );
    final candidate = await showEditor<Map<String, Object?>>(
      context,
      'قيود الحصة',
      (ctx, _) => formStack([
        sheetNote(ctx, _lessonSummary(entry)),
        check(
          violation == null,
          violation ?? 'صلاحيات المعلم تشمل المادة والصف.',
        ),
        check(
          available && !blocked,
          blocked
              ? 'الفترة ممنوعة لهذه المادة'
              : available
              ? 'الفترة متاحة للمعلم والمادة'
              : teacherId == 0
              ? 'لم يُحدّد معلم لفحص إتاحته'
              : 'يوجد منع لإتاحة المعلم في هذه الفترة',
        ),
        check(within, within ? 'ضمن أوقات دوام الصف' : 'خارج أوقات دوام الصف'),
        sheetNote(ctx, locked ? 'الحصة مثبتة' : 'الحصة غير مقفلة'),
        if (!locked) ...[
          const Text(
            'بدائل للتبديل',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (alternatives.isEmpty)
            const Text('لا توجد بدائل مباشرة لهذه الحصة.'),
          for (final e in alternatives)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz),
              title: Text("${e['subject_name']}"),
              subtitle: Text("${e['day_name']} · ${e['slot_name']}"),
              onTap: () => Navigator.pop(ctx, e),
            ),
        ],
      ]),
    );
    if (candidate == null || !mounted || _swapping || _isGenerating) return;
    final confirm = await showEditor<bool>(
      context,
      'تأكيد التبديل',
      (ctx, _) => formStack([
        sheetNote(ctx, _lessonSummary(entry)),
        sheetNote(ctx, _lessonSummary(candidate)),
        sheetAction(
          'تأكيد التبديل',
          () => Navigator.pop(ctx, true),
          icon: Icons.swap_horiz,
        ),
      ]),
    );
    if (confirm == true &&
        mounted &&
        !_swapping &&
        !_isGenerating &&
        !_changingPin) {
      setState(() => _swapFirst = Map.from(entry));
      await _tapLesson(candidate, data);
    }
  }

  String _lessonSummary(Map<String, Object?> e) => [
    e['subject_name'],
    e['teacher_name'],
    e['grade_name'],
    e['section_name'],
    e['day_name'],
    e['slot_name'],
  ].whereType<String>().join(' · ');

  Future<void> _chooseMove(
    Map<String, Object?> e,
    Map<String, Object?> data,
  ) async {
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List).cast<Map<String, Object?>>();
    var dayId = _asInt(e['day_id']), slotId = _asInt(e['slot_id']);

    final ok = await showEditor<bool>(context, 'نقل الحصة', (ctx, update) {
      Widget choice(
        String label,
        String table,
        int id,
        ValueChanged<int> change,
      ) => labeled(
        label,
        DropdownButtonFormField<int>(
          initialValue: id,
          isExpanded: true,
          items: [
            for (final row in rows(table))
              DropdownMenuItem(
                value: _asInt(row['id']),
                child: Text("${row['name']}", overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) update(() => change(v));
          },
        ),
      );
      return formStack([
        sheetNote(ctx, _lessonSummary(e)),
        pair(
          choice('اليوم', 'days', dayId, (v) => dayId = v),
          choice('الحصة', 'slots', slotId, (v) => slotId = v),
        ),
        sheetAction(
          'فحص ونقل',
          () => Navigator.pop(ctx, true),
          icon: Icons.open_with,
        ),
      ]);
    });
    if (ok != true || !mounted) return;
    await _moveEntryToCell(
      source: e,
      section: rows('sections').firstWhere((s) => s['id'] == e['section_id']),
      day: rows('days').firstWhere((d) => d['id'] == dayId),
      slot: rows('slots').firstWhere((p) => p['id'] == slotId),
      allDays: rows('days'),
      allSlots: rows('slots'),
    );
    if (mounted) setState(() => _dayFilter = dayId);
  }

  Widget _readingTools({bool condensed = false}) {
    final ui = InterfaceSettings.instance;
    final style = condensed
        ? TextButton.styleFrom(
            textStyle: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontSize: 10),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(40, 40),
            visualDensity: VisualDensity.compact,
          )
        : null;
    return Wrap(
      spacing: 6,
      children: [
        TextButton.icon(
          style: style,
          onPressed: () {
            ui.compact = !ui.compact;
            ui.save();
          },
          icon: const Icon(Icons.density_small, size: 18),
          label: Text(ui.compact ? 'عرض مريح' : 'عرض مختصر'),
        ),
        TextButton.icon(
          style: style,
          onPressed: ui.toggleReading,
          icon: Icon(
            ui.reading ? Icons.fullscreen_exit : Icons.fullscreen,
            size: 18,
          ),
          label: Text(ui.reading ? 'إنهاء القراءة' : 'ملء الشاشة'),
        ),
      ],
    );
  }

  Future<void> _togglePin(Map<String, Object?> entry) async {
    if (_changingPin || _isGenerating || _swapping) return;
    setState(() {
      _changingPin = true;
      _pinningEntryId = _asInt(entry['id']);
    });
    try {
      final db = DatabaseService.instance;
      final yearId = await db.activeYearId();
      if (yearId == null) throw StateError('لا يوجد عام نشط.');
      final locked = _asInt(entry['is_locked']) != 1;
      await db.setEntryLock(
        yearId: yearId,
        sectionId: _asInt(entry['section_id']),
        dayId: _asInt(entry['day_id']),
        slotId: _asInt(entry['slot_id']),
        locked: locked,
      );
      final updated = await _loadData();
      if (!mounted) return;
      setState(() {
        _future = SynchronousFuture(updated);
        _swapFirst = null;
      });
      widget.onChanged();
      _flash(entry);
      _offerUndo(locked ? 'تم قفل الحصة في مكانها.' : 'تم فك قفل الحصة.');
    } catch (e) {
      if (mounted)
        showMessage(context, 'تعذر تحديث قفل الحصة: $e', error: true);
    } finally {
      if (mounted)
        setState(() {
          _changingPin = false;
          _pinningEntryId = null;
        });
    }
  }

  Future<void> _undoManualEdit() async {
    if (_swapping || _changingPin || _isGenerating) return;
    setState(() => _swapping = true);
    try {
      await DatabaseService.instance.undoLastManualEdit();
      if (!mounted) return;
      final updated = await _loadData();
      if (!mounted) return;
      setState(() {
        _swapFirst = null;
        _future = SynchronousFuture(updated);
      });
      widget.onChanged();
      showMessage(context, 'تم التراجع عن آخر تعديل يدوي.');
    } catch (e) {
      if (mounted) showMessage(context, 'تعذر التراجع: $e', error: true);
    } finally {
      if (mounted) setState(() => _swapping = false);
    }
  }

  void _offerUndo(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 8),
          action: DatabaseService.instance.canUndoManualEdit
              ? SnackBarAction(label: 'تراجع', onPressed: _undoManualEdit)
              : null,
        ),
      );
  }

  void _reload() {
    _swapFirst = null;
    _future = _loadData();
  }

  Future<Map<String, Object?>> _loadData() async {
    final db = DatabaseService.instance;
    final yearId = await db.activeYearId();
    final versionId = await db.activeVersionId(yearId);
    return {
      'year': await db.activeYear() ?? <String, Object?>{},
      'versionId': versionId,
      'version': versionId == null
          ? <String, Object?>{}
          : (await db.rows('timetable_versions')).firstWhere(
              (v) => v['id'] == versionId,
              orElse: () => <String, Object?>{},
            ),
      'sections': await db.sectionsDetailed(),
      'subjects': await db.rows('subjects', orderBy: 'name'),
      'teachers': await db.rows('teachers', orderBy: 'name'),
      'qualifications': await db.rows('teacher_subjects'),
      'teacherGrades': await db.rows('teacher_grades'),
      'teacherSubjectGrades': await db.rows('teacher_subject_grades'),
      'subjectBlockedSlots': await db.rows('subject_blocked_slots'),
      'days': await db.rows('school_days', orderBy: 'position'),
      'slots': await db.rows('time_slots', orderBy: 'position'),
      'entries': await db.entriesDetailed(versionId: versionId),
      'requirements': await db.requirementsDetailed(),
      'availability': await db.rows('teacher_availability'),
      'yearId': yearId,
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<Map<String, Object?>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return emptyState(
            icon: Icons.error_outline,
            title: 'تعذر تحميل الجدول',
            message: '${snapshot.error}',
          );
        if (!snapshot.hasData &&
            snapshot.connectionState != ConnectionState.done)
          return Center(child: CircularProgressIndicator());
        if (!snapshot.hasData)
          return emptyState(
            icon: Icons.info_outline,
            title: 'لا توجد بيانات',
            message: 'لم تُرجع قاعدة البيانات بيانات للجدول. حدّث الصفحة وحاول مرة أخرى.',
          );
        final data = snapshot.data!;
        if (widget.searchPage) return _searchOverview(data);
        final table = _previewTable(data);
        if (MediaQuery.sizeOf(context).width <= 1100 ||
            InterfaceSettings.instance.reading)
          return table;
        final entries = (data['entries'] as List).cast<Map<String, Object?>>();
        final selected = entries
            .where((e) => _entryKey(e) == _detailKey)
            .firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: table),
            const VerticalDivider(width: 1),
            SizedBox(
              width: 290,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: selected == null
                    ? Text('اختر حصة من الجدول لعرض تفاصيلها هنا.')
                    : _detailContent(selected, data),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _tableActions() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'تحديث',
        onPressed: _isGenerating ? null : () => setState(_reload),
        icon: const Icon(Icons.refresh),
      ),
      PopupMenuButton<String>(
        enabled: !_isGenerating,
        tooltip: 'أدوات الجدول',
        onSelected: (value) {
          if (value == 'undo') _undoManualEdit();
          if (value == 'advanced') _generateAutomatically(advanced: true);
          if (value == 'deep') _generateAutomatically(deep: true);
          if (value == 'constraints') _explainCurrentConstraints();
          if (value == 'preflight') _runPreflightOnly();
          if (value == 'teachers' || value == 'sections') {
            setState(() {
              _swapFirst = null;
              _viewMode = value == 'teachers' ? 'teacher' : 'section';
            });
          }
          if (value == 'zoom')
            setState(() => _cellScale = _cellScale == 1 ? 1.25 : 1);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'teachers',
            child: Text('عرض جدول المعلم'),
          ),
          const PopupMenuItem(
            value: 'sections',
            child: Text('عرض جميع الصفوف'),
          ),
          PopupMenuItem(
            value: 'undo',
            enabled: DatabaseService.instance.canUndoManualEdit,
            child: const Text('تراجع عن آخر تعديل يدوي'),
          ),
          PopupMenuItem(
            value: 'advanced',
            child: Text('خيارات البحث ومقارنة الحلول'),
          ),
          const PopupMenuItem(
            value: 'deep',
            child: Text('بحث معمّق على الهاتف'),
          ),
          PopupMenuItem(value: 'constraints', child: Text('شرح القيود')),
          PopupMenuItem(value: 'preflight', child: Text('فحص قبل التوزيع')),
          PopupMenuItem(
            value: 'zoom',
            child: Text('تكبير / تصغير خلايا الجدول'),
          ),
        ],
      ),
    ],
  );

  Widget _searchOverview(Map<String, Object?> data) {
    final entries = (data['entries'] as List).cast<Map<String, Object?>>();
    final requirements = (data['requirements'] as List)
        .cast<Map<String, Object?>>();
    final requested = requirements.fold<int>(
      0,
      (n, r) => n + _asInt(r['weekly_lessons']),
    );
    final pins = entries.where((e) => _asInt(e['is_locked']) == 1).length;
    final method = _strategy ?? (entries.isEmpty ? 0 : 1);
    final c = Theme.of(context).colorScheme;
    Widget segmented(
      List<String> choices,
      int active,
      ValueChanged<int> choose,
    ) => Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Row(
        children: [
          for (final (i, title) in choices.indexed)
            Expanded(
              child: Material(
                borderRadius: BorderRadius.circular(10),
                color: i == active ? c.surface : Colors.transparent,
                child: InkWell(
                  onTap: _isGenerating ? null : () => choose(i),
                  child: Semantics(
                    selected: i == active,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 13,
                        horizontal: 3,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: i == active ? c.primary : c.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return ListView(
      key: const ValueKey('distribution-scroll'),
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 22),
      children: [
        Text('توزيع الجدول', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 22),
        StudioCard(
          tone: StudioTone.lavender,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Glyphs.wandSparkles, color: c.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'طريقة التوزيع',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              segmented(
                const ['توزيع جديد', 'تحسين الحالي', 'إصلاح الجدول'],
                method,
                (i) => setState(() {
                  _strategy = i;
                  _priority = i == 2 ? 'minimal_changes' : 'teacher_gaps';
                }),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(switch (method) {
                  0 => 'إنشاء توزيع جديد مع الاحتفاظ بالحصص المثبّتة وحفظ النسخة السابقة.',
                  1 => 'البحث عن ترتيب أفضل مع احترام الحصص المثبّتة وأولوية البحث المختارة.',
                  _ => 'إصلاح الجدول الحالي مع تفضيل أقل عدد من التغييرات.',
                }, style: TextStyle(color: c.onPrimaryContainer, fontSize: 12)),
              ),
              const SizedBox(height: 18),
              const Text(
                'أولوية البحث',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey('priority-$method'),
                initialValue: _priority,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: 'teacher_gaps',
                    child: Text('فراغات أقل للمعلمين'),
                  ),
                  DropdownMenuItem(
                    value: 'balanced_subjects',
                    child: Text('توازن توقيت المواد'),
                  ),
                  DropdownMenuItem(
                    value: 'minimal_changes',
                    child: Text('أقل تغييرات على الجدول'),
                  ),
                  DropdownMenuItem(
                    value: 'all',
                    child: Text('مقارنة الأولويات الثلاث'),
                  ),
                ],
                onChanged: _isGenerating
                    ? null
                    : (v) {
                        if (v != null) setState(() => _priority = v);
                      },
              ),
              const SizedBox(height: 16),
              const Text(
                'وقت البحث',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              segmented(
                const ['٣٠ ثانية', '٣ دقائق', '١٠ دقائق'],
                [30, 180, 600].indexOf(_seconds),
                (i) => setState(() => _seconds = [30, 180, 600][i]),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _isGenerating
                    ? null
                    : () => _generateAutomatically(method: method),
                icon: const Icon(Glyphs.wandSparkles, size: 19),
                label: Text(_isGenerating ? 'جارٍ البحث…' : 'تجربة التوزيع'),
              ),
              const SizedBox(height: 10),
              Text(
                'يعمل البحث على الجهاز دون إنترنت. تُفحص النتيجة قبل اعتمادها، وتبقى النسخة السابقة في الأرشيف.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'توزيع الأسبوع كاملاً',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        StudioCard(
          tone: StudioTone.teal,
          padding: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Wrap(
              spacing: 30,
              runSpacing: 18,
              children: [
                _ResultMetric(value: '$requested', label: 'حصة مطلوبة'),
                _ResultMetric(
                  value: '${entries.length}',
                  label: 'في الجدول الحالي',
                ),
                _ResultMetric(value: '$pins', label: 'حصة مثبتة'),
              ],
            ),
          ),
        ),
        SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _isGenerating ? null : _generateAutomatically,
          icon: const Icon(Icons.auto_awesome),
          label: Text(_isGenerating ? 'جارٍ البحث…' : 'إصلاح الجدول ثم تحسينه'),
        ),
        SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('start-deep-schedule-search'),
          onPressed: _isGenerating
              ? null
              : () => _generateAutomatically(deep: true),
          icon: const Icon(Icons.account_tree_outlined),
          label: const Text('بحث معمّق على الهاتف'),
        ),
        SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _isGenerating
              ? null
              : () => _generateAutomatically(advanced: true),
          icon: const Icon(Icons.compare_arrows),
          label: Text('أولويات البحث ومقارنة الحلول'),
        ),
        SizedBox(height: 18),
        StudioCard(
          tone: StudioTone.gold,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: Text('فحص جاهزية المدرسة'),
                subtitle: Text('مراجعة المعلمين والمتطلبات والسعة المتاحة'),
                trailing: const Icon(Icons.chevron_left),
                onTap: _isGenerating ? null : _runPreflightOnly,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.lightbulb_outline),
                title: Text('شرح القيود'),
                subtitle: Text('ما الذي يمنع الحل وما التعديل المقترح؟'),
                trailing: const Icon(Icons.chevron_left),
                onTap: _isGenerating ? null : _explainCurrentConstraints,
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        Text(
          'تظهر متابعة البحث وأزرار الإيقاف والاستئناف أثناء العمل. تُفعّل النتيجة الكاملة بعد التحقق منها، وتبقى النسخة السابقة في الأرشيف.',
        ),
      ],
    );
  }

  Color _subjectColor(Map<String, Object?> entry) {
    final subjectId = _asInt(entry['subject_id'] ?? entry['id']);
    final studio = InterfaceSettings.instance.studio;
    final name = '${entry['subject_name'] ?? entry['name'] ?? ''}';
    return studio.subjectColor
        ? lessonPalette(Theme.of(context).colorScheme, subjectId, name).$3
        : Theme.of(context).colorScheme.primary;
  }

  int? _highlightSubject;

  Widget _subjectLegend(List<Map<String, Object?>> subjects) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: const ValueKey('timetable-subject-legend'),
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const StudioIcon(
                  Icons.palette_outlined,
                  tone: StudioTone.teal,
                  size: 34,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'مفتاح ألوان المواد',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_highlightSubject != null)
                  IconButton(
                    tooltip: 'إلغاء تمييز المادة',
                    onPressed: () => setState(() => _highlightSubject = null),
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 19),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, bounds) {
                const gap = 7.0;
                final labelWidth = MediaQuery.textScalerOf(context).scale(126);
                final columns = ((bounds.maxWidth + gap) / (labelWidth + gap))
                    .floor()
                    .clamp(1, 5);
                final width = (bounds.maxWidth - (columns - 1) * gap) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final subject in subjects)
                      SizedBox(
                        width: width,
                        child: _subjectLegendItem(subject),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _subjectLegendItem(Map<String, Object?> subject) {
    final id = _asInt(subject['id']);
    final name = '${subject['name']}';
    final selected = _highlightSubject == id;
    final accent = _subjectColor(subject);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: Color.alphaBlend(
            accent.withValues(alpha: selected ? .22 : .09),
            scheme.surface,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: selected ? accent : accent.withValues(alpha: .22),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('timetable-subject-$id'),
            onTap: () =>
                setState(() => _highlightSubject = selected ? null : id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: accent,
                      ),
                      child: const SizedBox(width: 6, height: 17),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: scheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewTable(Map<String, Object?> data) {
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List).cast<Map<String, Object?>>();
    final sections = rows('sections'),
        teachers = rows('teachers'),
        subjects = rows('subjects'),
        entries = rows('entries'),
        requirements = rows('requirements');
    final days = rows('days')
        .where(
          (d) =>
              d['is_active'] == 1 || entries.any((e) => e['day_id'] == d['id']),
        )
        .toList();
    final slots = rows('slots')
        .where(
          (s) =>
              s['kind'] == 'lesson' ||
              entries.any((e) => e['slot_id'] == s['id']),
        )
        .toList();
    if (sections.isEmpty || days.isEmpty || slots.isEmpty)
      return emptyState(
        icon: Icons.calendar_month_outlined,
        title: 'أكمل بيانات المدرسة',
        message: 'أضف الصفوف من إعداد الجدول > الصفوف والشعب، وأوقات الدوام من إعدادات المدرسة.',
      );
    final section = sections.firstWhere(
      (s) => s['id'] == _sectionFilter,
      orElse: () => sections.first,
    );
    final day = days.firstWhere(
      (d) => d['id'] == _dayFilter,
      orElse: () => days.first,
    );
    final teacher = teachers.isEmpty
        ? <String, Object?>{}
        : teachers.firstWhere(
            (t) => t['id'] == _teacherFilter,
            orElse: () => teachers.first,
          );
    final isDaily = _viewMode == 'day', isTeacher = _viewMode == 'teacher';
    final chosen = isDaily
        ? day['id']
        : isTeacher
        ? teacher['id']
        : section['id'];
    final options = isDaily
        ? days
        : isTeacher
        ? teachers
        : sections;
    final version = (data['version'] as Map).cast<String, Object?>();
    final requested = requirements.fold<int>(
      0,
      (sum, r) => sum + _asInt(r['weekly_lessons']),
    );
    final width = _viewMode == 'list'
        ? (MediaQuery.sizeOf(context).width - 84).clamp(180.0, 900.0)
        : ((MediaQuery.sizeOf(context).width > 700 ? 148.0 : 126.0) *
                  _cellScale)
              .clamp(104.0, 240.0);
    final height =
        (_viewMode == 'list'
            ? (InterfaceSettings.instance.compact ? 64.0 : 83.0)
            : (InterfaceSettings.instance.compact ? 140.0 : 156.0)) *
        _cellScale *
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    Widget header(String title, [String subtitle = '']) => SizedBox(
      width: width,
      height: 62,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    Widget cell(
      Map<String, Object?> currentDay,
      Map<String, Object?> slot,
      Map<String, Object?>? currentSection, {
      double? matrixWidth,
    }) {
      final matrix = matrixWidth != null;
      final matching = entries
          .where(
            (e) =>
                e['day_id'] == currentDay['id'] &&
                e['slot_id'] == slot['id'] &&
                (isTeacher
                    ? e['teacher_id'] == teacher['id']
                    : e['section_id'] == currentSection?['id']),
          )
          .toList();
      final allowed =
          currentSection != null &&
          slot['kind'] == 'lesson' &&
          _asInt(slot['is_available'], fallback: 1) == 1 &&
          _isAllowedLessonCell(
            section: currentSection,
            day: currentDay,
            slot: slot,
            allDays: rows('days'),
            allSlots: rows('slots'),
            requirements: requirements,
          );
      Future<void> edit(Map<String, Object?>? entry) async {
        final target = entry == null
            ? currentSection
            : sections.firstWhere(
                (s) => s['id'] == entry['section_id'],
                orElse: () => <String, Object?>{},
              );
        if (target == null || target.isEmpty) return;
        if (entry == null && !allowed) return;
        await _editCell(
          target,
          currentDay,
          slot,
          entry,
          rows('slots'),
          entries,
          requirements,
          subjects,
          teachers,
          rows('qualifications'),
          rows('teacherGrades'),
          rows('teacherSubjectGrades'),
          rows('days'),
        );
      }

      Widget lesson(Map<String, Object?> e) {
        final color = _subjectColor(e);
        final studio = InterfaceSettings.instance.studio;
        final subject = _asInt(e['subject_id']);
        final swapSelected = _swapFirst?['id'] == e['id'];
        final reasons = _reasonsFor(data);
        final swapAllowed =
            !swapSelected &&
            reasons.containsKey(e['id']) &&
            reasons[e['id']] == null;
        final scheme = Theme.of(context).colorScheme;
        final subjectStyle = studioSubject(
          subject,
          '${e['subject_name'] ?? 'حصة'}',
        );
        final (tint, normalInk, _) = lessonPalette(
          scheme,
          subject,
          '${e['subject_name'] ?? 'حصة'}',
        );
        final background = swapSelected || swapAllowed
            ? Color.alphaBlend(
                (swapSelected ? swapSourceColor : swapTargetColor).withValues(
                  alpha: .18,
                ),
                tint,
              )
            : _flashKey == _entryKey(e)
            ? scheme.primaryContainer
            : tint;
        final ink = background == tint ? normalInk : studioInk(background);
        final focused =
            e['section_id'] == _highlightSectionId &&
            e['day_id'] == _highlightDayId &&
            e['slot_id'] == _highlightSlotId;
        final content = Opacity(
          opacity:
              _highlightSubject != null && e['subject_id'] != _highlightSubject
              ? .3
              : 1,
          child: Material(
            color: background,
            shape: RoundedRectangleBorder(
              borderRadius: _viewMode == 'list'
                  ? BorderRadiusDirectional.horizontal(
                      start: Radius.circular(studio.radius),
                      end: const Radius.circular(4),
                    )
                  : BorderRadius.circular(matrix ? 9 : studio.radius),
              side: BorderSide(
                color: swapSelected
                    ? swapSourceColor
                    : swapAllowed
                    ? swapTargetColor
                    : focused
                    ? Colors.orange
                    : studio.subjectColor &&
                          studio.subjectBorders.containsKey(subject)
                    ? color
                    : _viewMode == 'list'
                    ? Theme.of(context).colorScheme.outlineVariant
                    : Colors.transparent,
                width: swapSelected || swapAllowed || focused ? 2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              key: ValueKey(
                'lesson-${e['section_id']}-${e['day_id']}-${e['slot_id']}',
              ),
              onTap: _swapping
                  ? null
                  : () {
                      if (_showSwapInstructions || _swapFirst != null) {
                        _tapLesson(e, data);
                      } else {
                        _openDetails(e, data);
                      }
                    },
              onLongPress: _changingPin || _isGenerating || _swapping
                  ? null
                  : () => _togglePin(e),
              child: Stack(
                children: [
                  if (_viewMode == 'list')
                    Center(
                      child: Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          12,
                          6,
                          studio.padding / 2,
                          6,
                        ),
                        child: Row(
                          children: [
                            if (studio.icons) ...[
                              Container(
                                width: 33,
                                height: 33,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: .21),
                                ),
                                child: Text(
                                  subjectStyle.$1,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                            ],
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${e['subject_name'] ?? 'مادة'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (studio.details) const SizedBox(height: 4),
                                  if (studio.details)
                                    Text(
                                      'الصف ${displayGradeName(e['grade_name'])} · الشعبة ${e['section_name'] ?? ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 11,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: ValueKey('lesson-details-${e['id']}'),
                              tooltip: 'تفاصيل الحصة',
                              onPressed: _swapping
                                  ? null
                                  : () => _openDetails(e, data),
                              icon: Icon(
                                Icons.chevron_left,
                                size: 20,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (matrix)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isTeacher && studio.icons)
                                Text(
                                  subjectStyle.$1,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 9,
                                    height: 1,
                                  ),
                                ),
                              Text(
                                '${e['subject_name'] ?? 'مادة'}'.replaceFirst(
                                  ' ',
                                  '\n',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 12,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (studio.details && !swapSelected)
                                Text(
                                  isTeacher
                                      ? '${displayGradeName(e['grade_name'])} / ${e['section_name'] ?? ''}'
                                      : '${e['teacher_name'] ?? ''}',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 9,
                                    height: 1.35,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    WeeklyLessonContent(
                      subject: '${e['subject_name'] ?? 'مادة'}',
                      teacher: isTeacher
                          ? '${displayGradeName(e['grade_name'])} · ${e['section_name'] ?? ''}'
                          : '${e['teacher_name'] ?? 'غير مسند'}',
                      time: '${slot['start_time']} – ${slot['end_time']}',
                      color: ink,
                      showDetails: studio.details,
                    ),
                  if (_viewMode == 'list' && studio.subjectColor)
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(width: 4, color: color),
                      ),
                    ),
                  if (_viewMode != 'list' && !matrix)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        tooltip: 'تفاصيل الحصة',
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        onPressed: _swapping
                            ? null
                            : () => _openDetails(e, data),
                        icon: const Icon(Icons.info_outline, size: 16),
                      ),
                    ),
                  if (swapSelected || (!matrix && swapAllowed))
                    Positioned(
                      bottom: 3,
                      right: 8,
                      left: matrix ? 2 : 38,
                      child: Text(
                        swapSelected ? '✓ الأولى' : '⇄ متاح للتبديل',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: swapSelected || swapAllowed
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_changingPin && _pinningEntryId == _asInt(e['id']))
                    const Positioned(
                      bottom: 8,
                      right: 8,
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  if (_asInt(e['is_locked']) == 1)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Icon(Icons.lock_outline, size: 12, color: color),
                    ),
                ],
              ),
            ),
          ),
        );
        if (matrix ||
            _asInt(e['is_locked']) == 1 ||
            isTeacher ||
            _changingPin ||
            _isGenerating ||
            _swapFirst != null ||
            _swapping)
          return content;
        return Stack(
          fit: StackFit.expand,
          children: [
            content,
            PositionedDirectional(
              bottom: 2,
              start: _viewMode == 'list' ? 4 : null,
              end: _viewMode == 'list' ? null : 2,
              child: Tooltip(
                message: 'اسحب من هنا لنقل الحصة',
                child: LongPressDraggable<Map<String, Object?>>(
                  data: Map.from(e),
                  feedback: _dragFeedback(e),
                  childWhenDragging: const Icon(
                    Icons.drag_indicator,
                    color: Colors.grey,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(_viewMode == 'list' ? 4 : 10),
                    child: Icon(
                      Icons.drag_indicator,
                      size: _viewMode == 'list' ? 14 : 20,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }

      final content = matching.isEmpty
          ? Material(
              color: matrix
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: matrix
                    ? BorderSide.none
                    : BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
              ),
              child: InkWell(
                onTap: allowed ? () => edit(null) : null,
                child: Center(
                  child: Text(
                    matrix || allowed ? '—' : 'غير متاحة',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            )
          : matching.length == 1
          ? lesson(matching.first)
          : SingleChildScrollView(
              child: Column(
                children: [
                  Text(
                    'تعارض: أكثر من حصة',
                    style: TextStyle(color: Colors.red, fontSize: 10),
                  ),
                  for (final e in matching)
                    SizedBox(height: height, child: lesson(e)),
                ],
              ),
            );
      return SizedBox(
        width: matrixWidth ?? width,
        height: matrix
            ? (InterfaceSettings.instance.compact
                      ? 52
                      : isTeacher
                      ? 70
                      : 64) *
                  MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4)
            : height,
        child: DragTarget<Map<String, Object?>>(
          onWillAcceptWithDetails: (d) =>
              allowed &&
              matching.isEmpty &&
              _asInt(d.data['is_locked']) != 1 &&
              d.data['section_id'] == currentSection['id'],
          onAcceptWithDetails: (d) => _moveEntryToCell(
            source: d.data,
            section: currentSection!,
            day: currentDay,
            slot: slot,
            allDays: rows('days'),
            allSlots: rows('slots'),
          ),
          builder: (context, candidates, rejected) => DecoratedBox(
            decoration: BoxDecoration(
              border: candidates.isEmpty
                  ? null
                  : Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
            ),
            child: content,
          ),
        ),
      );
    }

    if (_viewMode == 'list') {
      return Column(
        children: [
          Padding(
            key: const ValueKey('sticky-table-controls'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: StudioCard(
              tone: StudioTone.blue,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'الجدول',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'اختر الصف واطّلع على الحصص أو عدّلها',
                      style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('class-selector-${section['id']}'),
                          initialValue: section['id'] as int,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'الصف / الشعبة',
                          ),
                          items: [
                            for (final s in sections)
                              DropdownMenuItem(
                                value: s['id'] as int,
                                child: Text(
                                  'الصف ${displayGradeName(s['grade_name'])} · ${s['section_name']}',
                                ),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _swapFirst = null;
                            _sectionFilter = v;
                          }),
                        ),
                      ),
                      const SizedBox(width: 7),
                      if (widget.onReports != null)
                        IconButton.outlined(
                          tooltip: 'التقارير والتصدير',
                          onPressed: widget.onReports,
                          icon: const Icon(Icons.file_download_outlined),
                        ),
                    ],
                  ),
                  SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final mode in [('section', 'مصفوفة أسبوعية')])
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(mode.$2),
                            selected: _viewMode == mode.$1,
                            selectedColor: InterfaceSettings.instance.studio
                                .colors(
                                  Theme.of(context).brightness ==
                                      Brightness.dark,
                                )['nav'],
                            labelStyle: TextStyle(
                              fontSize: 11,
                              color: _viewMode == mode.$1 ? Colors.white : null,
                            ),
                            onSelected: (_) => setState(() {
                              _swapFirst = null;
                              _viewMode = mode.$1;
                            }),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.swap_horiz, size: 16),
                          label: const Text(
                            'تبديل',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: _toggleSwapMode,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 10),
                  StudioDayStrip(
                    days: days,
                    selected: day['id'],
                    onSelected: (selected) =>
                        setState(() => _dayFilter = selected['id'] as int),
                  ),
                  Row(
                    children: [
                      Expanded(child: _readingTools(condensed: true)),
                      _tableActions(),
                    ],
                  ),
                  if (_showSwapInstructions ||
                      _swapFirst != null ||
                      _swapping ||
                      DatabaseService.instance.canUndoManualEdit)
                    _swapBanner(data),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              key: const ValueKey('daily-lessons'),
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
              children: [
                for (final slot in slots)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                studioNumber(slot['start_time'] ?? '—'),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'الحصة ${studioNumber(slots.indexOf(slot) + 1)}',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: cell(day, slot, section)),
                      ],
                    ),
                  ),
                Text(
                  'اضغط الحصة لعرض إجراءاتها. عند التبديل اختر الحصة الثانية. الضغط المطوّل اختصار للقفل.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final isMatrix = _viewMode == 'section';
    final weeklyBody = ListView(
      key: const ValueKey('weekly-timetable'),
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'الجدول الدراسي',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (widget.onReports != null)
              IconButton(
                tooltip: 'التقارير والتصدير',
                onPressed: widget.onReports,
                icon: const Icon(Glyphs.fileText, size: 20),
              ),
            _tableActions(),
          ],
        ),
        if (!isMatrix && !isTeacher) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              onPressed: _isGenerating ? null : _generateAutomatically,
              icon: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(_isGenerating ? 'جارٍ التوزيع…' : 'توزيع الحصص'),
            ),
          ),
          SizedBox(height: 20),
          PreviewStats(
            distributed: entries.length,
            requiredCount: requested,
            sections: sections.length,
            teachers: teachers.length,
          ),
          SizedBox(height: 20),
          Text(
            'النسخة النشطة: ${version['name'] ?? 'لم ينشأ جدول بعد'}',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        SizedBox(height: 12),
        StudioCard(
          tone: StudioTone.blue,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerLow,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Row(
                        children: [
                          for (final (id, label) in const [
                            ('section', 'جدول الصف'),
                            ('teacher', 'جدول المعلم'),
                          ])
                            Expanded(
                              child: Semantics(
                                selected: _viewMode == id,
                                child: Material(
                                  color: _viewMode == id
                                      ? Theme.of(context).colorScheme.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => setState(() {
                                      _swapFirst = null;
                                      _viewMode = id;
                                    }),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                        label,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: _viewMode == id
                                              ? Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey('$_viewMode-$chosen'),
                            initialValue: chosen as int?,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: isDaily
                                  ? 'اليوم'
                                  : isTeacher
                                  ? 'المعلم'
                                  : 'الصف / الشعبة',
                            ),
                            items: [
                              for (final o in options)
                                DropdownMenuItem(
                                  value: o['id'] as int,
                                  child: Text(
                                    isDaily || isTeacher
                                        ? '${o['name']}'
                                        : '${o['grade_name']} / ${o['section_name']}',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() {
                              if (isDaily) {
                                _dayFilter = v;
                              } else if (isTeacher) {
                                _swapFirst = null;
                                _teacherFilter = v;
                              } else {
                                _swapFirst = null;
                                _sectionFilter = v;
                              }
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x1812a88c),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${studioNumber(entries.where((e) => e[isTeacher ? 'teacher_id' : 'section_id'] == chosen).length)} حصة',
                              style: TextStyle(
                                fontSize: 12,
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.tealAccent
                                    : const Color(0xff08755f),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          studioNumber((data['year'] as Map)['name'] ?? ''),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _readingTools(condensed: true),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ActionChip(
                                label: const Text(
                                  'تبديل',
                                  style: TextStyle(fontSize: 11),
                                ),
                                avatar: const Icon(Icons.swap_horiz, size: 17),
                                onPressed: _toggleSwapMode,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'تصغير الخلايا',
                                onPressed: _cellScale <= .8
                                    ? null
                                    : () => setState(
                                        () => _cellScale =
                                            ((_cellScale * 10).round() - 1)
                                                .clamp(8, 15) /
                                            10,
                                      ),
                                icon: const Icon(Icons.zoom_out, size: 19),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'تكبير الخلايا',
                                onPressed: _cellScale >= 1.5
                                    ? null
                                    : () => setState(
                                        () => _cellScale =
                                            ((_cellScale * 10).round() + 1)
                                                .clamp(8, 15) /
                                            10,
                                      ),
                                icon: const Icon(Icons.zoom_in, size: 19),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (isMatrix || isTeacher)
                LayoutBuilder(
                  builder: (context, bounds) {
                    const periodWidth = 23.0;
                    final matrixWidth =
                        (((bounds.maxWidth - periodWidth - 16) / days.length -
                                    4) *
                                _cellScale)
                            .clamp(33.0, 150.0)
                            .toDouble();
                    final periods = slots.where(
                      (slot) =>
                          slot['kind'] == 'lesson' &&
                          (_asInt(slot['is_available'], fallback: 1) == 1 ||
                              entries.any(
                                (entry) =>
                                    (isTeacher
                                        ? entry['teacher_id'] == teacher['id']
                                        : entry['section_id'] ==
                                              section['id']) &&
                                    entry['slot_id'] == slot['id'],
                              )),
                    );
                    Widget caption(String text, double w) => SizedBox(
                      width: w,
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              caption('#', periodWidth),
                              for (final day in days)
                                caption('${day['name']}', matrixWidth + 4),
                            ],
                          ),
                          const SizedBox(height: 8),
                          for (final (i, slot) in periods.indexed)
                            Row(
                              children: [
                                caption(studioNumber(i + 1), periodWidth),
                                for (final day in days)
                                  Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: cell(
                                      day,
                                      slot,
                                      isTeacher ? null : section,
                                      matrixWidth: matrixWidth,
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    );
                  },
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 70,
                              child: Text(
                                isDaily ? 'الحصة' : 'اليوم / الحصة',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ),
                            for (final c in isDaily ? sections : slots)
                              Padding(
                                padding: const EdgeInsets.all(2),
                                child: header(
                                  isDaily
                                      ? displayGradeName(c['grade_name'])
                                      : '${c['name']}',
                                  isDaily
                                      ? 'الشعبة ${c['section_name']}'
                                      : '${c['start_time'] ?? ''} – ${c['end_time'] ?? ''}',
                                ),
                              ),
                          ],
                        ),
                        for (final row in isDaily ? slots : days)
                          Row(
                            children: [
                              SizedBox(
                                width: 70,
                                child: Text(
                                  '${row['name']}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              for (final col in isDaily ? sections : slots)
                                Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: cell(
                                    isDaily ? day : row,
                                    isDaily ? row : col,
                                    isTeacher
                                        ? null
                                        : isDaily
                                        ? col
                                        : section,
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isMatrix || isTeacher
                            ? 'اضغط الحصة لعرض إجراءاتها. الضغط المطوّل اختصار للقفل.'
                            : 'اضغط الحصة لعرض إجراءاتها، أو انقلها بمقبض السحب إلى خلية فارغة.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (subjects.isNotEmpty) ...[
          const SizedBox(height: 12),
          _subjectLegend(subjects),
        ],
      ],
    );
    return Column(
      children: [
        if (_showSwapInstructions || _swapFirst != null || _swapping)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _swapBanner(data),
          ),
        Expanded(child: weeklyBody),
      ],
    );
  }

  Widget _dragFeedback(Map<String, Object?> entry) => Material(
    color: Colors.transparent,
    child: Opacity(
      opacity: .9,
      child: SizedBox(
        width: 128,
        height: 58,
        child: Card(
          color: const Color(0xFF28314F),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(
                '${entry['subject_name']}\n${entry['teacher_name'] ?? 'غير مسند'}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  bool _isAllowedLessonCell({
    required Map<String, Object?> section,
    required Map<String, Object?> day,
    required Map<String, Object?> slot,
    required List<Map<String, Object?>> allDays,
    required List<Map<String, Object?>> allSlots,
    required List<Map<String, Object?>> requirements,
  }) {
    final lessonSlots =
        allSlots
            .where(
              (s) =>
                  s['kind'] == 'lesson' &&
                  _asInt(s['is_available'], fallback: 1) == 1,
            )
            .toList()
          ..sort((a, b) => TimetableOrdering.compare(a, b));
    final rank = lessonSlots.indexWhere(
      (s) => _asInt(s['id']) == _asInt(slot['id']),
    );
    if (rank < 0 || rank > 6) return false;
    final activeDays = allDays
        .where((candidate) => _asInt(candidate['is_active'], fallback: 1) == 1)
        .toList();
    final weeklyDemand = requirements
        .where((req) => _asInt(req['section_id']) == _asInt(section['id']))
        .fold<int>(0, (sum, req) => sum + _asInt(req['weekly_lessons']));
    return rank <
        SchoolTimetablePolicy.dailyLimit(
          section: section,
          day: day,
          activeDays: activeDays,
          lessonSlots: lessonSlots,
          weeklyDemand: weeklyDemand,
        );
  }

  Future<void> _editCell(
    Map<String, Object?> section,
    Map<String, Object?> day,
    Map<String, Object?> slot,
    Map<String, Object?>? entry,
    List<Map<String, Object?>> slots,
    List<Map<String, Object?>> allEntries,
    List<Map<String, Object?>> allRequirements,
    List<Map<String, Object?>> allSubjects,
    List<Map<String, Object?>> allTeachers,
    List<Map<String, Object?>> qualifications,
    List<Map<String, Object?>> teacherGrades,
    List<Map<String, Object?>> teacherSubjectGrades,
    List<Map<String, Object?>> allDays,
  ) async {
    final sectionId = section['id'] as int;
    final orderedLessonSlots =
        slots
            .where(
              (s) =>
                  s['kind'] == 'lesson' &&
                  _asInt(s['is_available'], fallback: 1) == 1,
            )
            .toList()
          ..sort((a, b) => TimetableOrdering.compare(a, b));
    final periodRank = orderedLessonSlots.indexWhere(
      (s) => s['id'] == slot['id'],
    );
    if (periodRank < 0 ||
        !_isAllowedLessonCell(
          section: section,
          day: day,
          slot: slot,
          allDays: allDays,
          allSlots: slots,
          requirements: allRequirements,
        )) {
      showMessage(
        context,
        'هذه الحصة خارج الحد المخصص لهذا الصف في هذا اليوم. '
        'يمكنك تغيير العدد من إعداد الجدول > الحصص المخصصة لكل صف.',
        error: true,
      );
      return;
    }
    final sectionRequirements = allRequirements
        .where((r) => r['section_id'] == sectionId)
        .toList();
    final subjectIds = sectionRequirements.map((r) => r['subject_id']).toSet();
    final availableSubjects = subjectIds.isEmpty
        ? allSubjects
        : allSubjects.where((s) => subjectIds.contains(s['id'])).toList();
    if (availableSubjects.isEmpty) {
      showMessage(context, 'أضف مادة أولاً.');
      return;
    }
    int? selectedSubject =
        entry?['subject_id'] as int? ?? availableSubjects.first['id'] as int;
    int? selectedTeacher = entry?['teacher_id'] as int?;
    final assignmentPolicy = TeacherAssignmentPolicy(
      qualifications: qualifications,
      teacherGrades: teacherGrades,
      teacherSubjectGrades: teacherSubjectGrades,
    );
    final sectionGradeId = _asInt(section['grade_id']);
    final result = await showEditor<Map<String, Object?>>(
      context,
      entry == null ? 'إضافة حصة' : 'تعديل الحصة',
      (ctx, update) {
        final qualifiedIds = qualifications
            .where((q) => q['subject_id'] == selectedSubject)
            .map((q) => q['teacher_id'])
            .toSet();
        final teacherOptions = allTeachers
            .where(
              (t) =>
                  qualifiedIds.contains(t['id']) &&
                  selectedSubject != null &&
                  assignmentPolicy.isGradeAllowed(
                    _asInt(t['id']),
                    selectedSubject!,
                    sectionGradeId,
                  ),
            )
            .toList();
        final selectedTeacherAvailable =
            selectedTeacher == null ||
            teacherOptions.any((t) => t['id'] == selectedTeacher);
        return formStack([
          sheetNote(
            ctx,
            "${displayGradeName(section['grade_name'])} / ${section['section_name']} · ${day['name']} · ${slot['name']}",
          ),
          labeled(
            'المادة',
            DropdownButtonFormField<int>(
              initialValue: selectedSubject,
              isExpanded: true,
              items: availableSubjects.map((subject) {
                final subjectColor = _subjectColor(subject);
                return DropdownMenuItem<int>(
                  value: subject['id'] as int,
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 28,
                        decoration: BoxDecoration(
                          color: subjectColor,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '${subject['name']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (v) => update(() {
                selectedSubject = v;
                selectedTeacher = null;
              }),
            ),
          ),
          labeled(
            'المعلم المسموح',
            DropdownButtonFormField<int?>(
              key: ValueKey(selectedSubject),
              initialValue: selectedTeacherAvailable ? selectedTeacher : null,
              isExpanded: true,
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_off_outlined,
                        color: Color(0xFFB87419),
                        size: 19,
                      ),
                      SizedBox(width: 8),
                      Text('غير مسند حالياً'),
                    ],
                  ),
                ),
                ...teacherOptions.map(
                  (t) => DropdownMenuItem<int?>(
                    value: t['id'] as int,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          color: Color(0xFF16845B),
                          size: 19,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${t['name']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              onChanged: (v) => update(() => selectedTeacher = v),
            ),
          ),
          if (teacherOptions.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                qualifiedIds.isEmpty
                    ? 'لا يوجد معلم مؤهل لهذه المادة. يمكن إبقاء الحصة دون معلم، لكن لا يجوز إسنادها إلى معلم غير مؤهل.'
                    : 'لا يوجد معلم مسموح له بهذه المادة في الصف المحدد. راجع «البيانات > المعلمون» لتصحيح صفوف المادة؛ لن يُسمح بحفظ إسناد مخالف.',
                style: TextStyle(color: Colors.deepOrange, fontSize: 12),
              ),
            ),

          sheetAction(
            'حفظ الحصة',
            _asInt(entry?['is_locked']) == 1
                ? null
                : () => Navigator.pop(ctx, <String, Object?>{
                    'subject_id': selectedSubject,
                    'teacher_id': selectedTeacher,
                  }),
            icon: Icons.check,
          ),
          if (entry != null && _asInt(entry['is_locked']) != 1)
            sheetAction(
              'حذف الحصة',
              () => Navigator.pop(ctx, <String, Object?>{'delete': true}),
              icon: Icons.delete_outline,
              danger: true,
            ),
          if (entry != null && _asInt(entry['is_locked']) == 1)
            TextButton(
              onPressed: () =>
                  Navigator.pop(ctx, <String, Object?>{'toggle_lock': true}),
              child: const Text('إزالة التثبيت'),
            ),
        ]);
      },
    );
    if (result == null) return;
    if (result['toggle_lock'] == true) {
      try {
        final yearId = await DatabaseService.instance.activeYearId();
        if (yearId == null) throw StateError('لا يوجد عام نشط.');
        await DatabaseService.instance.setEntryLock(
          yearId: yearId,
          sectionId: sectionId,
          dayId: _asInt(day['id']),
          slotId: _asInt(slot['id']),
          locked: _asInt(entry?['is_locked']) != 1,
        );
        if (mounted) {
          setState(_reload);
          widget.onChanged();
          showMessage(context, 'تم تحديث تثبيت الحصة.');
        }
      } catch (error) {
        if (mounted) showMessage(context, '$error', error: true);
      }
      return;
    }
    if (_asInt(entry?['is_locked']) == 1) {
      if (mounted)
        showMessage(context, 'أزل تثبيت الحصة قبل تعديلها أو حذفها.');
      return;
    }
    if (result['delete'] == true) {
      if (!await confirmAction(
        context,
        'حذف الحصة',
        'هل تريد حذف الحصة المحددة؟',
      ))
        return;
      try {
        final db = await DatabaseService.instance.database;
        final yearId = await DatabaseService.instance.activeYearId();
        final versionId = yearId == null
            ? null
            : await DatabaseService.instance.ensureEditableActiveVersion(
                yearId,
              );
        if (versionId == null)
          throw StateError('لا توجد نسخة نشطة قابلة للتعديل.');
        final cloned = await db.query(
          'timetable_entries',
          where: 'version_id=? AND section_id=? AND day_id=? AND slot_id=?',
          whereArgs: [versionId, sectionId, day['id'], slot['id']],
          limit: 1,
        );
        if (cloned.isEmpty)
          throw StateError('لم يتم العثور على الحصة في نسخة العمل.');
        final deleted = await db.delete(
          'timetable_entries',
          where: 'id=? AND is_locked=0',
          whereArgs: [cloned.first['id']],
        );
        if (deleted != 1)
          throw StateError('الحصة مثبتة أو تغيرت؛ لم يتم حذفها.');
        await db.update(
          'timetable_versions',
          {
            'status': 'قيد التعديل',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id=?',
          whereArgs: [versionId],
        );
        if (mounted) {
          showMessage(context, 'تم حذف الحصة.');
          setState(_reload);
          widget.onChanged();
        }
      } catch (e) {
        if (mounted) showMessage(context, 'تعذر حذف الحصة: $e', error: true);
      }
      return;
    }
    final newEntry = <String, Object?>{
      'id': entry?['id'] ?? -1,
      'section_id': sectionId,
      'subject_id': result['subject_id'],
      'teacher_id': result['teacher_id'],
      'room_id': entry?['room_id'],
      'day_id': day['id'],
      'slot_id': slot['id'],
      'version_id':
          entry?['version_id'] ??
          (await DatabaseService.instance.activeVersionId(
            await DatabaseService.instance.activeYearId(),
          )),
      'subject_name': availableSubjects.firstWhere(
        (s) => s['id'] == result['subject_id'],
      )['name'],
      'section_name': section['section_name'],
      'grade_id': section['grade_id'],
      'grade_name': section['grade_name'],
      'teacher_name': result['teacher_id'] == null
          ? null
          : allTeachers.firstWhere(
              (t) => t['id'] == result['teacher_id'],
            )['name'],
    };
    if (newEntry['version_id'] == null) {
      showMessage(context, 'لا يوجد عام دراسي نشط.', error: true);
      return;
    }
    final entriesForScan =
        allEntries.where((e) => e['id'] != entry?['id']).toList()
          ..add(newEntry);
    final slotsForScan = slots;
    final dbService = DatabaseService.instance;
    final scanSections = await dbService.sectionsDetailed();
    final scanTeacherGrades = await dbService.rows('teacher_grades');
    final scanTeacherSubjectGrades = await dbService.rows(
      'teacher_subject_grades',
    );
    final scanBlockedSlots = await dbService.rows('subject_blocked_slots');
    final scanAvailability = await dbService.rows('teacher_availability');
    const conflictScanner = ConflictDetectionService();
    final issues = conflictScanner.scan(
      entries: entriesForScan,
      requirements: allRequirements,
      sections: scanSections,
      slots: slotsForScan,
      teachers: allTeachers,
      qualifications: qualifications,
      days: allDays,
      teacherGrades: scanTeacherGrades,
      teacherSubjectGrades: scanTeacherSubjectGrades,
      subjectBlockedSlots: scanBlockedSlots,
      teacherAvailability: scanAvailability,
      enforceQualifications: true,
    );
    final baselineIssues = conflictScanner.scan(
      entries: allEntries,
      requirements: allRequirements,
      sections: scanSections,
      slots: slotsForScan,
      teachers: allTeachers,
      qualifications: qualifications,
      days: allDays,
      teacherGrades: scanTeacherGrades,
      teacherSubjectGrades: scanTeacherSubjectGrades,
      subjectBlockedSlots: scanBlockedSlots,
      teacherAvailability: scanAvailability,
      enforceQualifications: true,
    );
    bool existedBefore(ConflictIssue issue) => baselineIssues.any(
      (before) =>
          before.type == issue.type &&
          before.message == issue.message &&
          before.sectionId == issue.sectionId &&
          before.teacherId == issue.teacherId &&
          before.subjectId == issue.subjectId &&
          before.dayId == issue.dayId &&
          before.slotId == issue.slotId,
    );
    final newCoverageWarnings = issues
        .where(
          (i) =>
              i.type == 'توزيع المادة على كل أيام الأسبوع' &&
              i.sectionId == sectionId &&
              !existedBefore(i),
        )
        .toList();
    final blockers = <ConflictIssue>[
      ...issues.where(
        (i) =>
            i.severity == 'خطأ مانع' &&
            i.dayId == day['id'] &&
            i.slotId == slot['id'] &&
            // Actual cell/teacher conflicts remain blocked; missing day coverage alone
            // is a quality issue that can be repaired by the distribution engine later.
            (i.sectionId == sectionId ||
                (result['teacher_id'] != null &&
                    i.teacherId == result['teacher_id'])),
      ),
    ];
    if (blockers.isNotEmpty) {
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('لا يمكن حفظ الحصة بسبب تعارض'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: blockers
                    .map(
                      (i) => ListTile(
                        leading: const Icon(
                          Icons.error_outline,
                          color: Colors.red,
                        ),
                        title: Text(i.type),
                        subtitle: Text(i.message),
                      ),
                    )
                    .toList(),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('رجوع للتعديل'),
              ),
            ],
          ),
        );
      return;
    }
    try {
      final yearId = await DatabaseService.instance.activeYearId();
      if (yearId == null) throw StateError('لا يوجد عام دراسي نشط.');
      final writableVersionId = await DatabaseService.instance
          .ensureEditableActiveVersion(yearId);
      if (writableVersionId == null)
        throw StateError('لا توجد نسخة نشطة قابلة للتعديل.');
      int? targetEntryId;
      if (entry != null) {
        final db = await DatabaseService.instance.database;
        final cloned = await db.query(
          'timetable_entries',
          where: 'version_id=? AND section_id=? AND day_id=? AND slot_id=?',
          whereArgs: [writableVersionId, sectionId, day['id'], slot['id']],
          limit: 1,
        );
        if (cloned.isNotEmpty) targetEntryId = cloned.first['id'] as int;
      }
      final values = Map<String, Object?>.from(newEntry)
        ..['version_id'] = writableVersionId
        ..remove('id')
        ..remove('subject_name')
        ..remove('section_name')
        ..remove('teacher_name');
      await DatabaseService.instance.saveEntry(values, entryId: targetEntryId);
      if (mounted) {
        _flash({
          'section_id': sectionId,
          'day_id': day['id'],
          'slot_id': slot['id'],
        });
        _offerUndo(
          newCoverageWarnings.isNotEmpty
              ? 'تم حفظ الحصة. توجد ملاحظة حول توزيع مادة على كل أيام الدوام؛ استخدم «توزيع الحصص» لإعادة التوازن قبل الاعتماد.'
              : result['teacher_id'] == null
              ? 'حُفظت الحصة دون معلم؛ راجع التحذيرات قبل الاعتماد.'
              : 'تم حفظ الحصة دون تعارضات مانعة.',
        );
        setState(_reload);
        widget.onChanged();
      }
    } catch (e) {
      if (mounted)
        showMessage(
          context,
          'تعذر حفظ الحصة. قد تكون الخلية مشغولة: $e',
          error: true,
        );
    }
  }

  PreflightResult _inspectBeforeScheduling(Map<String, Object?> data) {
    final result = const PreflightInspectionService().inspect(
      sections: (data['sections'] as List).cast<Map<String, Object?>>(),
      requirements: (data['requirements'] as List).cast<Map<String, Object?>>(),
      teachers: (data['teachers'] as List).cast<Map<String, Object?>>(),
      subjects: (data['subjects'] as List).cast<Map<String, Object?>>(),
      qualifications: (data['qualifications'] as List)
          .cast<Map<String, Object?>>(),
      teacherGrades: (data['teacherGrades'] as List)
          .cast<Map<String, Object?>>(),
      teacherSubjectGrades: (data['teacherSubjectGrades'] as List)
          .cast<Map<String, Object?>>(),
      days: (data['days'] as List).cast<Map<String, Object?>>(),
      slots: (data['slots'] as List).cast<Map<String, Object?>>(),
      currentEntries: (data['entries'] as List).cast<Map<String, Object?>>(),
      availability: (data['availability'] as List).cast<Map<String, Object?>>(),
      subjectBlockedSlots: (data['subjectBlockedSlots'] as List)
          .cast<Map<String, Object?>>(),
    );
    if (data['yearId'] != null) return result;
    return PreflightResult([
      ...result.findings,
      const PreflightFinding(
        code: 'no_active_year',
        title: 'لا يوجد عام دراسي نشط',
        message: 'لم يتم تحديد عام دراسي نشط لحفظ النسخة الناتجة.',
        recommendation: 'اختر عاماً دراسياً نشطاً من إعدادات المدرسة.',
        blocking: true,
        category: 'الإعدادات',
      ),
    ]);
  }

  Future<bool> _showPreflight(
    PreflightResult result, {
    required bool allowContinue,
  }) async {
    if (!mounted) return false;
    final decision = await showDialog<bool>(
      context: context,
      barrierDismissible: !result.findings.any((f) => f.blocking),
      builder: (_) => PreflightDialog(result: result, allowContinue: allowContinue),
    );
    return decision == true && result.canStart;
  }

  Future<void> _runPreflightOnly() async {
    try {
      final data = await _loadData();
      final result = _inspectBeforeScheduling(data);
      await _showPreflight(result, allowContinue: false);
    } catch (e) {
      if (mounted)
        showMessage(context, 'تعذر إكمال الفحص المسبق: $e', error: true);
    }
  }

  Future<Map<String, Object?>?> _chooseSafeMoveAlternative({
    required Map<String, Object?> sourceEntry,
    required Map<String, Object?> section,
    required List<Map<String, Object?>> entries,
    required List<Map<String, Object?>> requirements,
    required List<Map<String, Object?>> teachers,
    required List<Map<String, Object?>> qualifications,
    required List<Map<String, Object?>> teacherGrades,
    required List<Map<String, Object?>> teacherSubjectGrades,
    required List<Map<String, Object?>> subjectBlockedSlots,
    required List<Map<String, Object?>> availability,
    required List<Map<String, Object?>> days,
    required List<Map<String, Object?>> slots,
    required List<dynamic> blockers,
  }) async {
    final sectionId = _asInt(section['id']);
    final entryId = _asInt(sourceEntry['id']);
    final teacherId = sourceEntry['teacher_id'] == null
        ? null
        : _asInt(sourceEntry['teacher_id']);
    final sectionEntries = entries
        .where((e) => _asInt(e['section_id']) == sectionId)
        .toList();
    final otherEntries = entries
        .where((e) => _asInt(e['id']) != entryId)
        .toList();
    final activeDays = days
        .where((d) => _asInt(d['is_active'], fallback: 1) == 1)
        .toList();
    final lessonSlots =
        slots
            .where(
              (slot) =>
                  slot['kind'] == 'lesson' &&
                  _asInt(slot['is_available'], fallback: 1) == 1,
            )
            .toList()
          ..sort((a, b) => TimetableOrdering.compare(a, b));
    final rankBySlot = <int, int>{
      for (var i = 0; i < lessonSlots.length; i++)
        _asInt(lessonSlots[i]['id']): i,
    };
    final blocked = <String>{
      for (final row in subjectBlockedSlots)
        '${_asInt(row['subject_id'])}:${_asInt(row['slot_id'])}',
    };
    final alternatives = <Map<String, Object?>>[];
    const hardIssues = <String>{
      'تعارض المعلم',
      'تعارض الشعبة',
      'تعارض القاعة',
      'تأهيل المعلم',
      'الصف غير مسموح للمعلم',
      'تعذر تحديد صف الشعبة',
      'فترة غير متاحة',
      'المعلم غير متاح في الفترة',
      'المادة في فترة ممنوعة',
      'يوم غير مفعل',
      'يوم غير معروف',
      'فترة غير معروفة',
      'متطلبات مكررة',
      'عدد حصص مطلوب غير صالح',
      'تكرار المادة خارج الفترة السادسة أو السابعة',
      'الحصة السابعة خارج الصف السادس يوم الأحد',
      'الحصة السابعة دون اضطرار',
      'تجاوز الحصة السابعة',
    };
    const softRuleTypes = <String>{
      'تكرار المادة يومياً',
      'تجاوز الحد اليومي',
      'حصص متتالية زائدة',
    };
    final scanner = const ConflictDetectionService();
    final baselineIssues = scanner.scan(
      entries: entries,
      requirements: requirements,
      sections: [section],
      slots: slots,
      teachers: teachers,
      qualifications: qualifications,
      days: days,
      teacherGrades: teacherGrades,
      teacherSubjectGrades: teacherSubjectGrades,
      subjectBlockedSlots: subjectBlockedSlots,
      teacherAvailability: availability,
    );
    bool existedBefore(ConflictIssue issue) => baselineIssues.any(
      (before) =>
          before.type == issue.type &&
          before.message == issue.message &&
          before.sectionId == issue.sectionId &&
          before.teacherId == issue.teacherId &&
          before.subjectId == issue.subjectId &&
          before.dayId == issue.dayId,
    );

    final availabilityPolicy = TeacherAvailabilityPolicy(availability);
    for (final day in activeDays) {
      for (final slot in lessonSlots) {
        final dayId = _asInt(day['id']);
        final slotId = _asInt(slot['id']);
        if (dayId == _asInt(sourceEntry['day_id']) &&
            slotId == _asInt(sourceEntry['slot_id']))
          continue;
        if (sectionEntries.any(
          (e) =>
              _asInt(e['day_id']) == dayId &&
              _asInt(e['slot_id']) == slotId &&
              _asInt(e['id']) != entryId,
        ))
          continue;
        final rank = rankBySlot[slotId] ?? 0;
        if (rank > 6) continue;
        if (rank >= 6 &&
            !_isAllowedLessonCell(
              section: section,
              day: day,
              slot: slot,
              allDays: days,
              allSlots: slots,
              requirements: requirements,
            ))
          continue;
        if (teacherId != null &&
            !availabilityPolicy.isAvailable(
              teacherId: teacherId,
              dayId: dayId,
              slotId: slotId,
              gradeId: _asInt(section['grade_id']),
              subjectId: _asInt(sourceEntry['subject_id']),
            ))
          continue;
        if (blocked.contains('${_asInt(sourceEntry['subject_id'])}:$slotId'))
          continue;

        final candidate = Map<String, Object?>.from(sourceEntry)
          ..['day_id'] = dayId
          ..['slot_id'] = slotId;
        final prospective = [...otherEntries, candidate];
        final issues = scanner.scan(
          entries: prospective,
          requirements: requirements,
          sections: [section],
          slots: slots,
          teachers: teachers,
          qualifications: qualifications,
          days: days,
          teacherGrades: teacherGrades,
          teacherSubjectGrades: teacherSubjectGrades,
          subjectBlockedSlots: subjectBlockedSlots,
          teacherAvailability: availability,
        );
        final hasBlockingIssue = issues.any(
          (issue) =>
              issue.dayId == dayId &&
              (issue.sectionId == sectionId ||
                  (teacherId != null && issue.teacherId == teacherId)) &&
              ((issue.severity == 'خطأ مانع' &&
                      hardIssues.contains(issue.type) &&
                      issue.slotId == slotId) ||
                  (softRuleTypes.contains(issue.type) &&
                      !existedBefore(issue))),
        );
        if (!hasBlockingIssue) {
          alternatives.add({
            'day': day,
            'slot': slot,
            'day_id': dayId,
            'slot_id': slotId,
          });
        }
      }
    }

    if (!mounted) return null;
    final chosen = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعذر نقل الحصة إلى هذه الخلية'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'أسباب رفض النقل:',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 6),
                ...blockers
                    .take(4)
                    .map(
                      (issue) => Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Text(
                          '• ${issue.type}: ${issue.message}',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                const Divider(),
                Text(
                  alternatives.isEmpty
                      ? 'لم أعثر على خلية بديلة آمنة للحصة. راجع صلاحية المعلم والفترات المتاحة ثم أعد المحاولة.'
                      : 'هذه خلايا بديلة اجتازت فحص التعارضات. اختر واحدة لنقل الحصة إليها:',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 8),
                ...alternatives.take(12).map((alternative) {
                  final d = alternative['day'] as Map<String, Object?>;
                  final sl = alternative['slot'] as Map<String, Object?>;
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.check_circle_outline,
                      color: Colors.green,
                    ),
                    title: Text('${d['name']} — ${sl['name']}'),
                    subtitle: Text(
                      '${sl['start_time'] ?? ''}–${sl['end_time'] ?? ''}',
                    ),
                    onTap: () => Navigator.pop(ctx, alternative),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء')),
        ],
      ),
    );
    return chosen;
  }

  Future<void> _moveEntryToCell({
    required Map<String, Object?> source,
    required Map<String, Object?> section,
    required Map<String, Object?> day,
    required Map<String, Object?> slot,
    required List<Map<String, Object?>> allDays,
    required List<Map<String, Object?>> allSlots,
  }) async {
    final sectionId = _asInt(section['id']);
    final sourceDayId = _asInt(source['day_id']);
    final sourceSlotId = _asInt(source['slot_id']);
    final targetDayId = _asInt(day['id']);
    final targetSlotId = _asInt(slot['id']);
    if (sourceDayId == targetDayId && sourceSlotId == targetSlotId) return;
    try {
      final data = await _loadData();
      final entries = (data['entries'] as List).cast<Map<String, Object?>>();
      final sourceMatches = entries
          .where(
            (e) =>
                _asInt(e['section_id']) == sectionId &&
                _asInt(e['day_id']) == sourceDayId &&
                _asInt(e['slot_id']) == sourceSlotId,
          )
          .toList();
      if (sourceMatches.isEmpty)
        throw StateError(
          'لم تعد الحصة المصدر موجودة في النسخة الحالية. حدّث الجدول وحاول مجدداً.',
        );
      final sourceEntry = sourceMatches.first;
      final targetSlotMatches = allSlots
          .where((s) => _asInt(s['id']) == targetSlotId)
          .toList();
      final targetSlot = targetSlotMatches.isEmpty
          ? null
          : targetSlotMatches.first;
      if (targetSlot == null ||
          targetSlot['kind'] != 'lesson' ||
          _asInt(targetSlot['is_available'], fallback: 1) == 0) {
        throw StateError('الفترة المستهدفة ليست فترة تدريس متاحة.');
      }
      if (!_isAllowedLessonCell(
        section: section,
        day: day,
        slot: targetSlot,
        allDays: allDays,
        allSlots: allSlots,
        requirements: (data['requirements'] as List)
            .cast<Map<String, Object?>>(),
      )) {
        throw StateError(
          'لا يمكن نقل الحصة إلى هذه الفترة؛ الحصة السابعة مخصصة للصف السادس يوم الأحد فقط، وعند الحاجة.',
        );
      }
      final occupied = entries.any(
        (e) =>
            _asInt(e['section_id']) == sectionId &&
            _asInt(e['day_id']) == targetDayId &&
            _asInt(e['slot_id']) == targetSlotId,
      );
      if (occupied)
        throw StateError(
          'الخلية المستهدفة مشغولة. انقل الحصة إلى خلية فارغة أولاً؛ لا يتم استبدال الحصص تلقائياً.',
        );
      final candidate = Map<String, Object?>.from(sourceEntry)
        ..['day_id'] = targetDayId
        ..['slot_id'] = targetSlotId;
      final prospective =
          entries
              .where((e) => _asInt(e['id']) != _asInt(sourceEntry['id']))
              .toList()
            ..add(candidate);
      final requirementsForScan = (data['requirements'] as List)
          .cast<Map<String, Object?>>();
      final teachersForScan = (data['teachers'] as List)
          .cast<Map<String, Object?>>();
      final qualificationsForScan = (data['qualifications'] as List)
          .cast<Map<String, Object?>>();
      final teacherGradesForScan = (data['teacherGrades'] as List)
          .cast<Map<String, Object?>>();
      final teacherSubjectGradesForScan = (data['teacherSubjectGrades'] as List)
          .cast<Map<String, Object?>>();
      final blockedSlotsForScan = (data['subjectBlockedSlots'] as List)
          .cast<Map<String, Object?>>();
      final scanner = const ConflictDetectionService();
      final scanIssues = scanner.scan(
        entries: prospective,
        requirements: requirementsForScan,
        sections: (data['sections'] as List).cast<Map<String, Object?>>(),
        slots: allSlots,
        teachers: teachersForScan,
        qualifications: qualificationsForScan,
        days: allDays,
        teacherGrades: teacherGradesForScan,
        teacherSubjectGrades: teacherSubjectGradesForScan,
        subjectBlockedSlots: blockedSlotsForScan,
        teacherAvailability: (data['availability'] as List)
            .cast<Map<String, Object?>>(),
      );
      final baselineIssues = scanner.scan(
        entries: entries,
        requirements: requirementsForScan,
        sections: (data['sections'] as List).cast<Map<String, Object?>>(),
        slots: allSlots,
        teachers: teachersForScan,
        qualifications: qualificationsForScan,
        days: allDays,
        teacherGrades: teacherGradesForScan,
        teacherSubjectGrades: teacherSubjectGradesForScan,
        subjectBlockedSlots: blockedSlotsForScan,
        teacherAvailability: (data['availability'] as List)
            .cast<Map<String, Object?>>(),
      );
      final teacherId = sourceEntry['teacher_id'] == null
          ? null
          : _asInt(sourceEntry['teacher_id']);
      const hardIssueTypes = {
        'تعارض المعلم',
        'تعارض الشعبة',
        'تعارض القاعة',
        'تأهيل المعلم',
        'الصف غير مسموح للمعلم',
        'تعذر تحديد صف الشعبة',
        'فترة غير متاحة',
        'المعلم غير متاح في الفترة',
        'المادة في فترة ممنوعة',
        'يوم غير مفعل',
        'يوم غير معروف',
        'فترة غير معروفة',
        'متطلبات مكررة',
        'عدد حصص مطلوب غير صالح',
        'تكرار المادة خارج الفترة السادسة أو السابعة',
        'الحصة السابعة خارج الصف السادس يوم الأحد',
        'الحصة السابعة دون اضطرار',
        'تجاوز الحصة السابعة',
      };
      const softRuleTypes = {
        'تكرار المادة يومياً',
        'تجاوز الحد اليومي',
        'حصص متتالية زائدة',
      };
      bool relatedOnTargetDay(ConflictIssue issue) =>
          issue.dayId == targetDayId &&
          (issue.sectionId == sectionId ||
              (teacherId != null && issue.teacherId == teacherId));
      bool existedBefore(ConflictIssue issue) => baselineIssues.any(
        (before) =>
            before.type == issue.type &&
            before.message == issue.message &&
            before.sectionId == issue.sectionId &&
            before.teacherId == issue.teacherId &&
            before.subjectId == issue.subjectId &&
            before.dayId == issue.dayId,
      );
      final sourceSubjectId = _asInt(sourceEntry['subject_id']);
      final newCoverageIssue = scanIssues
          .where(
            (issue) =>
                issue.type == 'توزيع المادة على كل أيام الأسبوع' &&
                issue.sectionId == sectionId &&
                issue.subjectId == sourceSubjectId &&
                !existedBefore(issue),
          )
          .toList();
      final blockers = <ConflictIssue>[
        ...scanIssues.where(
          (issue) =>
              relatedOnTargetDay(issue) &&
              ((issue.severity == 'خطأ مانع' &&
                      issue.slotId == targetSlotId &&
                      hardIssueTypes.contains(issue.type)) ||
                  (softRuleTypes.contains(issue.type) &&
                      !existedBefore(issue))),
        ),
        ...newCoverageIssue,
      ];
      if (blockers.isNotEmpty) {
        final alternative = await _chooseSafeMoveAlternative(
          sourceEntry: sourceEntry,
          section: section,
          entries: entries,
          requirements: (data['requirements'] as List)
              .cast<Map<String, Object?>>(),
          teachers: (data['teachers'] as List).cast<Map<String, Object?>>(),
          qualifications: (data['qualifications'] as List)
              .cast<Map<String, Object?>>(),
          teacherGrades: (data['teacherGrades'] as List)
              .cast<Map<String, Object?>>(),
          teacherSubjectGrades: (data['teacherSubjectGrades'] as List)
              .cast<Map<String, Object?>>(),
          subjectBlockedSlots: (data['subjectBlockedSlots'] as List)
              .cast<Map<String, Object?>>(),
          availability: (data['availability'] as List)
              .cast<Map<String, Object?>>(),
          days: allDays,
          slots: allSlots,
          blockers: blockers,
        );
        if (alternative == null || !mounted) return;
        await _moveEntryToCell(
          source: sourceEntry,
          section: section,
          day: alternative['day'] as Map<String, Object?>,
          slot: alternative['slot'] as Map<String, Object?>,
          allDays: allDays,
          allSlots: allSlots,
        );
        return;
      }
      final yearId = data['yearId'] as int?;
      if (yearId == null) throw StateError('لا يوجد عام دراسي نشط.');
      final versionId = await DatabaseService.instance
          .ensureEditableActiveVersion(yearId);
      if (versionId == null)
        throw StateError('لا توجد نسخة عمل قابلة للتعديل.');
      final db = await DatabaseService.instance.database;
      final actual = await db.query(
        'timetable_entries',
        where: 'version_id=? AND section_id=? AND day_id=? AND slot_id=?',
        whereArgs: [versionId, sectionId, sourceDayId, sourceSlotId],
        limit: 1,
      );
      if (actual.isEmpty)
        throw StateError(
          'تعذر العثور على الحصة في نسخة العمل بعد التحقق. لم يُنفّذ النقل.',
        );
      await DatabaseService.instance.saveEntry({
        'day_id': targetDayId,
        'slot_id': targetSlotId,
        'version_id': versionId,
      }, entryId: _asInt(actual.first['id']));
      if (mounted) {
        _flash({
          'section_id': sectionId,
          'day_id': targetDayId,
          'slot_id': targetSlotId,
        });
        _offerUndo(
          'نُقلت الحصة إلى ${day['name']}، ${slot['name']} بعد فحص التعارضات.',
        );
        setState(_reload);
        widget.onChanged();
      }
    } catch (e) {
      if (mounted) showMessage(context, 'لم يتم نقل الحصة: $e', error: true);
    }
  }

  Map<String, Object?> _searchInput(Map<String, Object?> data) => {
    for (final key in [
      'sections',
      'requirements',
      'teachers',
      'qualifications',
      'teacherGrades',
      'teacherSubjectGrades',
      'subjectBlockedSlots',
      'days',
      'slots',
    ])
      key: data[key],
    'teacherAvailability': data['availability'],
    'softPriorities': Map<String, int>.from(
      InterfaceSettings.instance.softPriorities,
    ),
    'subjects': data['subjects'],
    'subjectPreferences': data['subjects'],
    'initialPlacements': data['entries'],
    'lockedPlacements': _schedulerMapList(data['entries'])
        .where((e) => _asInt(e['is_locked']) == 1)
        .toList(),
  };

  Future<void> _explainCurrentConstraints() async {
    try {
      final data = await _loadData();
      final reasons = const ConstraintExplanationService().explain(
        _searchInput(data),
      );
      if (mounted)
        await showConstraintExplanations(
          context,
          reasons,
          input: _searchInput(data),
        );
    } catch (error) {
      if (mounted) showMessage(context, '$error', error: true);
    }
  }

  Future<void> _generateAutomatically({
    bool advanced = false,
    int? method,
    bool deep = false,
  }) async {
    if (_isGenerating) return;
    setState(() => _isGenerating = true);
    try {
      final data = await _loadData();
      final preflight = _inspectBeforeScheduling(data);
      final continueAfterPreflight = !advanced && preflight.canStart
          ? true
          : await _showPreflight(preflight, allowContinue: true);
      if (!continueAfterPreflight) return;
      final yearId = data['yearId'] as int?;
      if (yearId == null) throw StateError('أنشئ عاماً دراسياً نشطاً أولاً.');
      // الجدولة التلقائية تخص المدرسة كلها دائماً، ولا تتأثر بمرشح العرض الذي قد يعرض شعبة واحدة.
      final allSections = (data['sections'] as List)
          .cast<Map<String, Object?>>();
      final allRequirements = (data['requirements'] as List)
          .cast<Map<String, Object?>>();
      if (allSections.isEmpty || allRequirements.isEmpty)
        throw StateError(
          'أضف الشعب وحدد الحصص الأسبوعية المطلوبة لكل مادة قبل بدء الجدولة.',
        );
      if (!advanced) {
        final proofs = const ConstraintExplanationService()
            .explain(_searchInput(data))
            .where((reason) => reason.proven)
            .toList();
        if (proofs.isNotEmpty) {
          if (mounted)
            await showConstraintExplanations(
              context,
              proofs,
              input: _searchInput(data),
            );
          return;
        }
      }
      final options = method != null
          ? <String, Object?>{'profile': _priority, 'seconds': _seconds}
          : advanced || deep
          ? await showDistributionOptions(context, deep: deep)
          : <String, Object?>{'profile': 'minimal_changes', 'seconds': 60};
      if (options == null || !mounted) return;
      final input = _searchInput(data);
      final profiles = options['profile'] == 'all'
          ? const ['minimal_changes', 'teacher_gaps', 'balanced_subjects']
          : ['${options['profile']}'];
      final alternatives = await showScheduleSearchDialog(
        context,
        input: {
          ...input,
          'initialPlacements': method == 0
              ? input['lockedPlacements']
              : input['initialPlacements'],
          'nodeLimit': deep ? 2000000 : 600000,
          'deepSearch': deep,
          'timeLimitMs': (options['seconds'] as int) * 1000,
        },
        profiles: profiles,
      );
      if (alternatives == null || alternatives.isEmpty || !mounted) return;
      for (final alternative in alternatives) {
        alternative['quality'] = ScheduleComparisonService.evaluate(
          entries: _schedulerMapList(alternative['placements']),
          slots: _schedulerMapList(data['slots']),
          days: _schedulerMapList(data['days']),
          requirements: allRequirements,
          before: _schedulerMapList(data['entries']),
        ).toMap();
      }
      for (var i = alternatives.length - 1; i > 0; i--) {
        for (var j = 0; j < i; j++) {
          if (const ScheduleComparisonService()
                  .compare(
                    _schedulerMapList(alternatives[i]['placements']),
                    _schedulerMapList(alternatives[j]['placements']),
                  )
                  .changedLessonCount ==
              0) {
            alternatives[j]['label'] =
                '${alternatives[j]['label']} / ${alternatives[i]['label']} (نفس الجدول)';
            alternatives.removeAt(i);
            break;
          }
        }
      }
      final selectedIndex = alternatives.length == 1
          ? 0
          : await showScheduleAlternativesDialog(
              context,
              alternatives: alternatives,
            );
      if (selectedIndex == null || !mounted) return;
      final generated = alternatives[selectedIndex];
      final result = SchedulerResult(
        placements: _schedulerMapList(generated['placements']),
        unscheduled: (generated['unscheduled'] as List).cast<String>(),
        requestedCount: generated['requestedCount'] as int,
        exploredNodes: generated['exploredNodes'] as int,
        searchLimitReached: generated['searchLimitReached'] as bool,
        dailySpreadIssues: (generated['dailySpreadIssues'] as List? ?? const [])
            .cast<String>(),
      );
      final fixedRows = _schedulerMapList(input['lockedPlacements']);
      bool samePlace(Map<String, Object?> a, Map<String, Object?> b) => const [
        'section_id',
        'subject_id',
        'teacher_id',
        'day_id',
        'slot_id',
        'room_id',
      ].every((key) => a[key] == b[key]);
      if (!fixedRows.every(
        (fixed) => result.placements.any((entry) => samePlace(entry, fixed)),
      )) {
        final explanations = const ConstraintExplanationService().explain(
          input,
        );
        if (mounted) await showConstraintExplanations(context, explanations);
        throw StateError(
          'لم توجد نتيجة تحافظ على كل الحصص المثبتة. يمكنك مواصلة البحث أو إزالة التثبيت عن الحصص المتعارضة.',
        );
      }
      // لا نثق بنتيجة محرك التوزيع وحدها: نفحص كل الحصص المراد حفظها
      // بمحرك التعارضات نفسه قبل عرض خيار الحفظ، ونمنع حفظ أي إسناد مخالف.
      final generatedIssues = const ConflictDetectionService().scan(
        entries: result.placements,
        requirements: allRequirements,
        sections: allSections,
        slots: (data['slots'] as List).cast<Map<String, Object?>>(),
        teachers: (data['teachers'] as List).cast<Map<String, Object?>>(),
        qualifications: (data['qualifications'] as List)
            .cast<Map<String, Object?>>(),
        days: (data['days'] as List).cast<Map<String, Object?>>(),
        teacherGrades: (data['teacherGrades'] as List)
            .cast<Map<String, Object?>>(),
        teacherSubjectGrades: (data['teacherSubjectGrades'] as List)
            .cast<Map<String, Object?>>(),
        subjectBlockedSlots: (data['subjectBlockedSlots'] as List)
            .cast<Map<String, Object?>>(),
        teacherAvailability: (data['availability'] as List)
            .cast<Map<String, Object?>>(),
        enforceQualifications: true,
      );
      // No assignment conflict may be saved. A shortage is tolerated only
      // for an explicitly incomplete draft; it must block any claimed-complete
      // result and is still shown as a blocking issue when the draft is opened.
      final dailySpreadBlockers = generatedIssues
          .where(
            (issue) =>
                issue.severity == 'خطأ مانع' &&
                issue.type == 'توزيع المادة على كل أيام الأسبوع',
          )
          .toList();
      // Completeness means more than meeting the raw lesson count. The final
      // independent checker can discover a daily-coverage violation even when
      // every requested lesson has a placement; such a result must be saved only
      // as an inactive draft, not rejected as an assignment conflict.
      final isComplete = result.complete && dailySpreadBlockers.isEmpty;
      final dailySpreadMessages = <String>{
        ...result.dailySpreadIssues,
        ...dailySpreadBlockers.map((issue) => issue.message),
      }.toList();
      final assignmentBlockers = generatedIssues
          .where(
            (issue) =>
                issue.type != 'تكرار توقيت المادة في أيام متتالية' &&
                // Shortage and daily-spread findings describe an incomplete result.
                // They remain visible, but do not block saving a clearly labelled,
                // inactive draft. Real teacher/section assignment clashes still block.
                !(!isComplete &&
                    (issue.type == 'نقص الحصص' ||
                        issue.type == 'توزيع المادة على كل أيام الأسبوع')),
          )
          .toList();
      if (assignmentBlockers.isNotEmpty) {
        final details = assignmentBlockers
            .take(8)
            .map((issue) => '• ${issue.type}: ${issue.message}')
            .join('\n');
        throw StateError(
          'أوقف الحفظ لأن الفحص النهائي اكتشف تعارضات في التوزيع الآلي:\n$details',
        );
      }
      if (!mounted) return;
      final fairnessNotes = generatedIssues
          .where((issue) => issue.type == 'تكرار توقيت المادة في أيام متتالية')
          .toList();

      final approve = !advanced && isComplete
          ? true
          : await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => AlertDialog(
                title: Text(
                  isComplete
                      ? 'نتيجة الجدولة مكتملة'
                      : 'نتيجة جزئية — تحتاج مراجعة',
                ),
                content: SizedBox(
                  width: 460,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _ResultMetric(
                                label: 'المطلوب',
                                value: '${result.requestedCount}',
                              ),
                            ),
                            Expanded(
                              child: _ResultMetric(
                                label: 'الموزع',
                                value: '${result.placements.length}',
                              ),
                            ),
                            Expanded(
                              child: _ResultMetric(
                                label: 'المتبقي',
                                value:
                                    '${result.requestedCount - result.placements.length}',
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 10),
                        Text(
                          'عُقد البحث المفحوصة: ${result.exploredNodes}${result.searchLimitReached ? ' (وصل البحث إلى الحد المحدد)' : ''}',
                        ),
                        if (dailySpreadMessages.isNotEmpty) ...[
                          SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .tertiaryContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE9C16A),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'تغطية الأيام تحتاج إلى استكمال',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Theme.of(context)
                                              .colorScheme
                                              .onTertiaryContainer
                                        : const Color(0xFF805400),
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'حتى إذا وُزّع العدد الأسبوعي كاملاً، لا يُعد الجدول مكتملاً إن غابت مادة مطلوب لها خمس حصص أسبوعياً أو أكثر عن أحد أيام الدوام. يمكنك حفظ هذه النتيجة كمسودة غير نشطة.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Theme.of(context)
                                              .colorScheme
                                              .onTertiaryContainer
                                        : const Color(0xFF805400),
                                  ),
                                ),
                                ...dailySpreadMessages
                                    .take(6)
                                    .map(
                                      (message) => Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          '• $message',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color:
                                                Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? Theme.of(context)
                                                      .colorScheme
                                                      .onTertiaryContainer
                                                : const Color(0xFF805400),
                                          ),
                                        ),
                                      ),
                                    ),
                                if (dailySpreadMessages.length > 6)
                                  Text(
                                    '... و${dailySpreadMessages.length - 6} ملاحظات أخرى',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color:
                                          Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Theme.of(context)
                                                .colorScheme
                                                .onTertiaryContainer
                                          : const Color(0xFF805400),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        if (fairnessNotes.isNotEmpty) ...[
                          SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .tertiaryContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE9C16A),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.balance_rounded,
                                      color: Color(0xFF9A6500),
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'ملاحظات عدالة التوزيع: ${fairnessNotes.length}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? Theme.of(context)
                                                    .colorScheme
                                                    .onTertiaryContainer
                                              : const Color(0xFF805400),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'هذه ليست تعارضات مانعة؛ تعني أن المادة ظهرت في الفترة نفسها بيومين متتاليين. حاول المحرك تقليلها، لكن قد تبقى عندما تمنع القيود الأخرى البدائل.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Theme.of(context)
                                              .colorScheme
                                              .onTertiaryContainer
                                        : const Color(0xFF805400),
                                  ),
                                ),
                                ...fairnessNotes
                                    .take(4)
                                    .map(
                                      (issue) => Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          '• ${issue.message}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color:
                                                Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? Theme.of(context)
                                                      .colorScheme
                                                      .onTertiaryContainer
                                                : const Color(0xFF805400),
                                          ),
                                        ),
                                      ),
                                    ),
                                if (fairnessNotes.length > 4)
                                  Text(
                                    '... و${fairnessNotes.length - 4} ملاحظات أخرى',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color:
                                          Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Theme.of(context)
                                                .colorScheme
                                                .onTertiaryContainer
                                          : const Color(0xFF805400),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        SizedBox(height: 10),
                        Text(
                          'يُسند التطبيق المعلمين تلقائياً وفق الاختصاصات والصفوف والنصاب والإتاحة. ويقارن محرك التوزيع حلولاً متعددة ضمن حد البحث لتحسين عدالة توزيع المواد والفترات. لا يسمح المحرك إطلاقاً بتزامن حصتين للمعلم نفسه؛ عند تعذر الحل تُحفظ النتيجة الجزئية مسودة فقط. الجدولة تشمل جميع شعب المدرسة ولا تتأثر بمرشح العرض.',
                        ),
                        SizedBox(height: 8),
                        Text(
                          isComplete
                              ? 'تم إسناد جميع الحصص إلى معلمين مؤهلين مع استيفاء التغطية المطلوبة للأيام. يمكنك حفظ الجدول الكامل كنسخة جديدة.'
                              : 'لم يكتمل الجدول أو لم تُستوفَ تغطية الأيام. راجع الأسباب أدناه؛ لن تتغير النسخة الحالية إلا إذا اخترت صراحة حفظ التوزيع المتاح كمسودة غير نشطة.',
                        ),
                        if (result.unscheduled.isNotEmpty) ...[
                          SizedBox(height: 12),
                          Text(
                            'الحصص غير الموزعة والأسباب',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.deepOrange,
                            ),
                          ),
                          ...result.unscheduled
                              .take(12)
                              .map(
                                (reason) => Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.warning_amber,
                                        size: 18,
                                        color: Colors.deepOrange,
                                      ),
                                      SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          reason,
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          if (result.unscheduled.length > 12)
                            Text(
                              '... و${result.unscheduled.length - 12} حالات أخرى',
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => showConstraintExplanations(
                      ctx,
                      const ConstraintExplanationService().explain({
                        ...input,
                        'searchLimitReached': result.searchLimitReached,
                      }),
                    ),
                    child: Text('شرح القيود والاقتراحات'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text('إغلاق دون حفظ'),
                  ),
                  if (isComplete)
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text('حفظ الجدول الكامل'),
                    )
                  else if (result.placements.isNotEmpty)
                    FilledButton.tonal(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text('حفظ المتاح كمسودة ناقصة'),
                    ),
                ],
              ),
            );
      if (approve == true) {
        {
          final reviewed = await showScheduleComparisonDialog(
            context,
            before: _schedulerMapList(data['entries']),
            after: result.placements,
            sections: allSections,
            teachers: _schedulerMapList(data['teachers']),
            subjects: _schedulerMapList(data['subjects']),
            days: _schedulerMapList(data['days']),
            slots: _schedulerMapList(data['slots']),
          );
          if (reviewed != true || !mounted) return;
        }
        final fresh = await _loadData();
        if (fresh['yearId'] != data['yearId'] ||
            fresh['versionId'] != data['versionId'] ||
            jsonEncode(_searchInput(fresh)) != jsonEncode(input)) {
          throw StateError(
            'تغيرت بيانات المدرسة أو الجدول أثناء البحث. أعد التوزيع لمراجعة النتيجة وفق البيانات الحالية.',
          );
        }
        final safeEntries = result.placements
            .map(
              (entry) => <String, Object?>{
                for (final key in [
                  'section_id',
                  'subject_id',
                  'teacher_id',
                  'day_id',
                  'slot_id',
                  'room_id',
                ])
                  key: entry[key],
                'is_locked': fixedRows.any((fixed) => samePlace(entry, fixed))
                    ? 1
                    : 0,
              },
            )
            .toList();
        final activeYear = (data['year'] as Map)['name']?.toString() ?? 'العام';
        final newId = await DatabaseService.instance.saveAsNewVersion(
          yearId: yearId,
          name:
              '${isComplete ? 'الجدول الأسبوعي التلقائي' : 'توزيع جزئي غير مكتمل'} ${DateTime.now().toString().substring(0, 16)}',
          entries: safeEntries,
          activate: isComplete,
          requireComplete: isComplete,
          expectedActiveVersionId: data['versionId'] as int?,
          notes: isComplete
              ? 'جدول كامل لجميع الشعب للعام $activeYear؛ الأولوية: ${generated['label'] ?? 'توزيع متوازن'}.'
              : 'توزيع آلي جزئي للعام $activeYear: وُزعت ${result.placements.length} من ${result.requestedCount} حصة. مسودة غير نشطة؛ بقي الجدول السابق نشطاً. يجب مراجعة الحصص المتبقية قبل الاعتماد.',
        );
        if (mounted)
          showMessage(
            context,
            isComplete
                ? 'تم توزيع ${result.placements.length}/${result.requestedCount} حصة واستبدال الجدول المعروض بالنسخة رقم $newId. النسخة السابقة محفوظة في الأرشيف.'
                : 'تم حفظ التوزيع الجزئي في النسخة رقم $newId كمسودة غير مكتملة. راجع فحص التعارضات وأكمل الحصص المتبقية.',
            error: !isComplete,
          );
        setState(_reload);
        widget.onChanged();
      }
    } catch (e) {
      if (mounted) showMessage(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }
}

class _ResultMetric extends StatelessWidget {
  const _ResultMetric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        value,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
    ],
  );
}
