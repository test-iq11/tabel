import 'blocked_period_grid.dart';
import '../../core/editor_sheet.dart';
import '../settings/design_studio.dart' show pickDesignColor;
import '../../core/studio_widgets.dart';
import '../../core/studio_cards.dart';
import '../../core/glyphs.dart';

import 'package:flutter/material.dart';

import '../../core/interface_settings.dart';

import '../../core/card_skin.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/ui_helpers.dart';
import '../../core/preview_widgets.dart';
import 'requirements_matrix.dart';
import 'constraint_impact_dialog.dart';
import '../../core/editor_navigation_guard.dart';
import '../../data/database_service.dart';

/// Normalizes Arabic text so searches work across common spelling variants.
String _normalizeArabicSearch(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const List<Color> _subjectPalette = <Color>[
  Color(0xFF6655BE),
  Color(0xFF16845B),
  Color(0xFF8A63C7),
  Color(0xFFE09B32),
  Color(0xFF168A9B),
  Color(0xFFD65B70),
  Color(0xFF5D7C2F),
  Color(0xFFB45F06),
  Color(0xFF4C64A8),
];

Color _displaySubjectColor(Map<String, Object?> subject, int index) {
  final custom = InterfaceSettings.instance.studio.subjectColors[subject['id']];
  if (custom != null) return custom;
  final raw = subject['color'];
  final stored = raw is int
      ? raw
      : (raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0);
  // Older databases gave every subject the same default blue; vary those
  // defaults by list position while preserving any custom user-selected color.
  if (stored > 0 && stored != 0xFF2196F3) return Color(stored);
  return _subjectPalette[index % _subjectPalette.length];
}

enum DataArea { teachers, requirements, subjects, settings }

class DataManagementPage extends StatelessWidget {
  const DataManagementPage({
    required this.onChanged,
    this.area = DataArea.settings,
    this.onOpenTeacher,
    this.onAvailability,
    this.navigationGuard,
    this.onRepair,
    super.key,
  });
  final VoidCallback onChanged;
  final DataArea area;
  final EditorNavigationGuard? navigationGuard;
  final VoidCallback? onRepair;
  final ValueChanged<int>? onOpenTeacher, onAvailability;

  @override
  Widget build(BuildContext context) {
    if (area == DataArea.settings) {
      // Grades and sections have their own tile in timetable setup.
      // Keep this screen limited to school information, days and bell times.
      return Scaffold(body: _SettingsTab(onChanged: onChanged));
    }
    final title = switch (area) {
      DataArea.teachers => 'المعلمون',
      DataArea.requirements => 'الحصص المطلوبة',
      DataArea.subjects => 'المواد والقيود',
      DataArea.settings => 'المدرسة',
    };
    return Scaffold(
      appBar:
          area == DataArea.teachers ||
              area == DataArea.requirements ||
              area == DataArea.subjects
          ? null
          : AppBar(title: Text(title)),
      body: switch (area) {
        DataArea.teachers => _TeachersTab(
          onChanged: onChanged,
          onOpenTeacher: onOpenTeacher,
          onAvailability: onAvailability,
        ),
        DataArea.requirements => _RequirementsTab(
          onChanged: onChanged,
          navigationGuard: navigationGuard,
        ),
        DataArea.subjects => _SubjectsTab(
          onChanged: onChanged,
          onRepair: onRepair,
        ),
        DataArea.settings => _SettingsTab(onChanged: onChanged),
      },
    );
  }
}

class GradesSectionsPage extends StatefulWidget {
  const GradesSectionsPage({
    required this.onChanged,
    this.onSection,
    this.onNeeds,
    super.key,
  });
  final ValueChanged<int>? onSection;
  final VoidCallback? onNeeds;
  final VoidCallback onChanged;
  @override
  State<GradesSectionsPage> createState() => _GradesSectionsTabState();
}

class _GradesSectionsTabState extends State<GradesSectionsPage> {
  final _opened = <Object?>{};
  Future<List<dynamic>> _load() async => Future.wait([
    DatabaseService.instance.gradesDetailed(),
    DatabaseService.instance.sectionsDetailed(),
    DatabaseService.instance.rows('stages', orderBy: 'position'),
    DatabaseService.instance.entriesDetailed(),
  ]);
  void _refresh() => setState(() {});

  Future<void> _addGrade(
    List<Map<String, Object?>> stages, {
    Map<String, Object?>? grade,
    List<Map<String, Object?>> sections = const [],
  }) async {
    final name = TextEditingController(text: grade?['name']?.toString() ?? '');
    final divisions = [
      for (final row in sections)
        TextEditingController(text: row['section_name'].toString()),
    ];
    if (divisions.isEmpty) divisions.add(TextEditingController(text: 'أ'));
    int? stageId = (grade?['stage_id'] ?? stages.firstOrNull?['id']) as int?;
    String? error;
    final ok = await showEditor<bool>(
      context,
      grade == null ? 'إضافة صف' : 'تعديل الصف والشعبة',
      (ctx, update) => formStack([
        labeled(
          'المرحلة',
          DropdownButtonFormField<int>(
            initialValue: stageId,
            isExpanded: true,
            items: [
              for (final st in stages)
                DropdownMenuItem(
                  value: st['id'] as int,
                  child: Text('${st['name']}'),
                ),
            ],
            onChanged: (v) => update(() => stageId = v),
          ),
        ),
        editField('اسم الصف', name),
        for (final (i, controller) in divisions.indexed)
          editField(
            divisions.length == 1
                ? 'اسم الشعبة'
                : 'اسم الشعبة ${studioNumber(i + 1)}',
            controller,
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(ctx).colorScheme.error),
          ),
        sheetAction('حفظ', () {
          if (stageId == null ||
              name.text.trim().isEmpty ||
              divisions.any((c) => c.text.trim().isEmpty) ||
              divisions.map((c) => c.text.trim()).toSet().length !=
                  divisions.length) {
            update(
              () => error = 'اختر المرحلة وأدخل اسم الصف وأسماء شُعب مختلفة.',
            );
            return;
          }
          Navigator.pop(ctx, true);
        }),
      ]),
    );
    if (ok != true || !mounted) return;
    try {
      final db = await DatabaseService.instance.database;
      await db.transaction((txn) async {
        final values = {'name': name.text.trim(), 'stage_id': stageId};
        final id = grade == null
            ? await txn.insert('grades', {
                ...values,
                'max_daily_lessons': 6,
                'position': 99,
              })
            : grade['id'] as int;
        if (grade != null)
          await txn.update('grades', values, where: 'id=?', whereArgs: [id]);
        if (sections.isEmpty) {
          await txn.insert('sections', {
            'name': divisions.first.text.trim(),
            'grade_id': id,
            'max_daily_lessons': grade?['max_daily_lessons'] ?? 6,
          });
        } else {
          // Temporary names allow two existing sections to exchange names atomically.
          final token = DateTime.now().microsecondsSinceEpoch;
          for (final (i, row) in sections.indexed) {
            if (row['section_name'] != divisions[i].text.trim())
              await txn.update(
                'sections',
                {'name': '__draft_${token}_$i'},
                where: 'id=? AND grade_id=?',
                whereArgs: [row['id'], id],
              );
          }
          for (final (i, row) in sections.indexed) {
            if (row['section_name'] != divisions[i].text.trim())
              await txn.update(
                'sections',
                {'name': divisions[i].text.trim()},
                where: 'id=? AND grade_id=?',
                whereArgs: [row['id'], id],
              );
          }
        }
      });
      if (mounted) {
        _refresh();
        widget.onChanged();
      }
    } catch (e) {
      if (mounted)
        showMessage(
          context,
          'تعذر حفظ الصف والشعب. تحقق من الأسماء. $e',
          error: true,
        );
    }
  }

  Future<void> _addSection(List<Map<String, Object?>> grades) async {
    final name = TextEditingController();
    int? gradeId = grades.isEmpty ? null : grades.first['id'] as int;

    final ok = await showEditor<bool>(
      context,
      'إضافة شعبة',
      (ctx, update) => formStack([
        labeled(
          'الصف',
          DropdownButtonFormField<int>(
            initialValue: gradeId,
            isExpanded: true,
            items: [
              for (final g in grades)
                DropdownMenuItem(
                  value: g['id'] as int,
                  child: Text(displayGradeName(g['name'])),
                ),
            ],
            onChanged: (v) => update(() => gradeId = v),
          ),
        ),
        editField('اسم الشعبة', name),
        sheetAction('حفظ', () => Navigator.pop(ctx, true)),
      ]),
    );
    if (ok != true) return;
    if (name.text.trim().isEmpty || gradeId == null) {
      if (mounted)
        showMessage(context, 'اختر الصف واكتب اسم الشعبة.', error: true);
      return;
    }
    try {
      await DatabaseService.instance.add('sections', {
        'grade_id': gradeId,
        'name': name.text.trim(),
        'max_daily_lessons': 6,
      });
      _refresh();
      widget.onChanged();
    } catch (e) {
      if (mounted)
        showMessage(
          context,
          'تعذر إضافة الشعبة. تحقق من عدم تكرار اسمها ضمن الصف نفسه. ($e)',
          error: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _load(),
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return emptyState(
          icon: Icons.error_outline,
          title: 'تعذر تحميل البيانات',
          message: '${snapshot.error}',
        );
      if (snapshot.connectionState != ConnectionState.done)
        return Center(child: CircularProgressIndicator());
      if (!snapshot.hasData)
        return emptyState(
          icon: Icons.info_outline,
          title: 'لا توجد بيانات',
          message: 'لم تُرجع قاعدة البيانات بيانات لهذا القسم.',
        );
      final grades = (snapshot.data![0] as List).cast<Map<String, Object?>>();
      final sections = (snapshot.data![1] as List).cast<Map<String, Object?>>();
      final stages = (snapshot.data![2] as List).cast<Map<String, Object?>>();
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
        children: [
          Text('الصفوف والشعب', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 18),
          StudioCard(
            tone: StudioTone.blue,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        stages.length == 1
                            ? '${stages.first['name']}'
                            : 'المراحل الدراسية',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => _addGrade(stages),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة صف'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (grades.isEmpty)
                  emptyState(
                    icon: Icons.school_outlined,
                    title: 'لا توجد صفوف',
                    message: 'أضف مرحلة دراسية ثم أنشئ الصف الأول.',
                  ),
                ...grades.map((grade) {
                  final gradeSections = sections
                      .where((s) => s['grade_id'] == grade['id'])
                      .toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: JadwaliCard(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${grade['name']}',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'تعديل الصف',
                                  icon: const Icon(Glyphs.pencilLine, size: 18),
                                  onPressed: () => _addGrade(
                                    stages,
                                    grade: grade,
                                    sections: gradeSections,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'إدارة الشعب',
                                  onPressed: () => setState(() {
                                    if (!_opened.add(grade['id']))
                                      _opened.remove(grade['id']);
                                  }),
                                  icon: const Icon(Icons.more_horiz, size: 18),
                                ),
                              ],
                            ),
                            for (final section in gradeSections) ...[
                              Text(
                                "الشعبة ${section['section_name']} · ${studioNumber((snapshot.data![3] as List).where((e) => e['section_id'] == section['id']).length)} حصة موزعة",
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Wrap(
                                children: [
                                  TextButton.icon(
                                    onPressed: widget.onSection == null
                                        ? null
                                        : () => widget.onSection!(
                                            section['id'] as int,
                                          ),
                                    icon: const Icon(
                                      Glyphs.arrowLeft,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'جدول الشعبة',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: widget.onNeeds,
                                    icon: const Icon(
                                      Glyphs.layoutGrid,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'متطلبات الحصص',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (_opened.contains(grade['id']) ||
                                gradeSections.isEmpty) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      displayGradeName(grade['name']),
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF28314F),
                                      ),
                                    ),
                                  ),
                                  Chip(
                                    backgroundColor: const Color(0xFFEEEAFB),
                                    label: Text(
                                      '${gradeSections.length} شعبة',
                                      style: TextStyle(
                                        color: Color(0xFF28314F),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'حذف الصف',
                                    onPressed: () async {
                                      if (await confirmAction(
                                        context,
                                        'حذف الصف',
                                        'سيُرفض الحذف إذا كان الصف مرتبطاً بشعب أو بيانات أخرى. هل تريد المتابعة؟',
                                      )) {
                                        try {
                                          await DatabaseService.instance.remove(
                                            'grades',
                                            grade['id'] as int,
                                          );
                                          _refresh();
                                          widget.onChanged();
                                        } catch (e) {
                                          if (context.mounted)
                                            showMessage(
                                              context,
                                              'تعذر حذف الصف لوجود ارتباطات: $e',
                                              error: true,
                                            );
                                        }
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.redAccent,
                                    ),
                                  ),
                                ],
                              ),
                              if (gradeSections.isEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(vertical: 6),
                                  child: Text(
                                    'لا توجد شعب مضافة لهذا الصف.',
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: gradeSections
                                    .map(
                                      (s) => InputChip(
                                        label: Text(
                                          '${s['section_name']}',
                                          style: TextStyle(
                                            color: Color(0xFF28314F),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        onDeleted: () async {
                                          if (await confirmAction(
                                            context,
                                            'حذف الشعبة',
                                            'سيتم حذف الشعبة إذا لم تمنع ارتباطات الجدول ذلك.',
                                          )) {
                                            try {
                                              await DatabaseService.instance
                                                  .remove(
                                                    'sections',
                                                    s['id'] as int,
                                                  );
                                              _refresh();
                                              widget.onChanged();
                                            } catch (e) {
                                              if (context.mounted)
                                                showMessage(
                                                  context,
                                                  'تعذر حذف الشعبة: $e',
                                                  error: true,
                                                );
                                            }
                                          }
                                        },
                                      ),
                                    )
                                    .toList(),
                              ),
                              SizedBox(height: 5),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () => _addSection(grades),
                                  icon: const Icon(Icons.add),
                                  label: Text('إضافة شعبة'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _SubjectsTab extends StatefulWidget {
  const _SubjectsTab({required this.onChanged, this.onRepair});
  final VoidCallback? onRepair;
  final VoidCallback onChanged;
  @override
  State<_SubjectsTab> createState() => _SubjectsTabState();
}

class _SubjectsTabState extends State<_SubjectsTab> {
  final _openSubjects = <int>{};
  static const _subjectOrderKey = 'jadwali_subject_display_order_v1';
  late Future<List<dynamic>> _dataFuture;
  final _pendingBlocks = <String>{};

  @override
  void initState() {
    super.initState();
    _dataFuture = _load();
  }

  Future<List<dynamic>> _load() async {
    final values = await Future.wait([
      DatabaseService.instance.rows('subjects', orderBy: 'name'),
      DatabaseService.instance.rows('time_slots', orderBy: 'position'),
      DatabaseService.instance.rows('subject_blocked_slots'),
      DatabaseService.instance.rows('section_subject_requirements'),
      DatabaseService.instance.rows('teacher_subjects'),
    ]);
    // sqflite/plugin adapters may expose query results as a read-only list.
    // A cast() alone is only a view; calling sort() on that view can throw
    // Unsupported operation: read-only. Copy to a growable list before sorting.
    // Copy every query result into growable, owned collections. SQLite/plugin
    // adapters can return fixed/read-only lists; a cast() is only a view and
    // sorting or reordering it can throw Unsupported operation: read-only.
    final subjects = (values[0] as List)
        .map((row) => Map<String, Object?>.from(row as Map))
        .toList(growable: true);
    final slots = (values[1] as List)
        .map((row) => Map<String, Object?>.from(row as Map))
        .toList(growable: true);
    final blockedRows = (values[2] as List)
        .map((row) => Map<String, Object?>.from(row as Map))
        .toList(growable: true);
    final prefs = await SharedPreferences.getInstance();
    final savedOrder = (prefs.getStringList(_subjectOrderKey) ?? <String>[])
        .map((value) => int.tryParse(value))
        .whereType<int>()
        .toList();
    final positionById = <int, int>{
      for (var i = 0; i < savedOrder.length; i++) savedOrder[i]: i,
    };
    subjects.sort((a, b) {
      final aId = a['id'] as int;
      final bId = b['id'] as int;
      final aPosition = positionById[aId] ?? 1 << 30;
      final bPosition = positionById[bId] ?? 1 << 30;
      final rank = aPosition.compareTo(bPosition);
      return rank != 0 ? rank : aId.compareTo(bId);
    });
    return <dynamic>[subjects, slots, blockedRows, values[3], values[4]];
  }

  void _reload() => setState(() {
    _dataFuture = _load();
  });

  Future<void> _reorderSubjects(
    List<Map<String, Object?>> subjects,
    int draggedId,
    int targetId,
  ) async {
    final from = subjects.indexWhere((subject) => subject['id'] == draggedId);
    final to = subjects.indexWhere((subject) => subject['id'] == targetId);
    if (from < 0 || to < 0 || from == to) return;
    final reordered = List<Map<String, Object?>>.from(subjects);
    final moved = reordered.removeAt(from);
    // When removing an item located before the target, the target shifts left.
    final insertionIndex = from < to ? to - 1 : to;
    reordered.insert(insertionIndex, moved);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _subjectOrderKey,
      reordered.map((subject) => '${subject['id']}').toList(),
    );
    if (mounted) setState(() => _dataFuture = _load());
    if (mounted)
      showMessage(
        context,
        'تم تغيير ترتيب المواد. سيُحفظ هذا الترتيب على الجهاز.',
      );
  }

  Future<void> _editSubject([Map<String, Object?>? item]) =>
      editSubjectData(context, item, () {
        _reload();
        widget.onChanged();
      }, widget.onRepair);
  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _dataFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return emptyState(
          icon: Icons.error_outline,
          title: 'تعذر تحميل البيانات',
          message: '${snapshot.error}',
        );
      if (!snapshot.hasData && snapshot.connectionState != ConnectionState.done)
        return Center(child: CircularProgressIndicator());
      if (!snapshot.hasData)
        return emptyState(
          icon: Icons.info_outline,
          title: 'لا توجد بيانات',
          message: 'لم تُرجع قاعدة البيانات بيانات لهذا القسم.',
        );
      final subjects = (snapshot.data![0] as List).cast<Map<String, Object?>>();
      final slots = (snapshot.data![1] as List).cast<Map<String, Object?>>();
      final blockedRows = (snapshot.data![2] as List)
          .cast<Map<String, Object?>>();
      return ListView(
        key: const PageStorageKey('subjects-list'),
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
        children: [
          Text(
            'المواد الدراسية',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${studioNumber(subjects.length)} مواد دراسية',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _editSubject(),
                icon: const Icon(Icons.add),
                label: const Text('إضافة مادة'),
              ),
            ],
          ),
          const SizedBox(height: 15),
          if (subjects.isEmpty)
            emptyState(
              icon: Icons.menu_book_outlined,
              title: 'لا توجد مواد',
              message: 'أضف المواد التي تدرسها المدرسة.',
            ),
          PreviewGrid(
            children: subjects.asMap().entries.map((subjectItem) {
              final index = subjectItem.key;
              final s = subjectItem.value;
              final subjectId = s['id'] as int;
              final subjectColor = _displaySubjectColor(s, index);
              final blockedIds = blockedRows
                  .where((r) => r['subject_id'] == subjectId)
                  .map((r) => r['slot_id'])
                  .toSet();
              final count = (snapshot.data![3] as List)
                  .where((row) => row['subject_id'] == subjectId)
                  .fold<int>(0, (n, row) => n + (row['weekly_lessons'] as int));
              final team = (snapshot.data![4] as List)
                  .where((row) => row['subject_id'] == subjectId)
                  .map((row) => row['teacher_id'])
                  .toSet()
                  .length;
              final card = StudioCard(
                tone: StudioTone.blue,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 43,
                          height: 43,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: subjectColor.withValues(alpha: .12),
                          ),
                          child: Icon(
                            const [
                              Icons.menu_book,
                              Icons.auto_stories_outlined,
                              Icons.translate,
                              Icons.calculate_outlined,
                              Icons.science_outlined,
                              Icons.public,
                              Icons.palette_outlined,
                              Icons.sports_volleyball_outlined,
                              Icons.favorite_outline,
                            ][index % 9],
                            color: subjectColor,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${s['name']}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${studioNumber(count)} حصة في الأسبوع',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'تعديل المادة',
                          onPressed: () => _editSubject(s),
                          icon: const Icon(Glyphs.pencilLine, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Divider(),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: subjectColor.withValues(alpha: .1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${studioNumber(team)} معلمين',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          key: ValueKey('subject-rules-$subjectId'),
                          onPressed: () => setState(() {
                            if (!_openSubjects.add(subjectId))
                              _openSubjects.remove(subjectId);
                          }),
                          icon: const Icon(Glyphs.slidersHorizontal, size: 16),
                          label: Text(
                            _openSubjects.contains(subjectId)
                                ? 'إخفاء القيود'
                                : 'إعداد القيود',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    if (_openSubjects.contains(subjectId)) ...[
                      const SizedBox(height: 8),
                      BlockedPeriodGrid(
                        subjectId: subjectId,
                        slots: slots,
                        blocked: blockedIds,
                        pending: _pendingBlocks,
                        onChanged: (slot, blocked) async {
                          final key = '$subjectId:${slot['id']}';
                          setState(() => _pendingBlocks.add(key));
                          try {
                            final choice = blocked
                                ? await previewSubjectBlockImpact(
                                    context,
                                    subjectId,
                                    {slot['id'] as int},
                                    canRepair: widget.onRepair != null,
                                  )
                                : 1;
                            if (choice == 0 || !mounted) return;
                            final db = await DatabaseService.instance.database;
                            await db.transaction((txn) async {
                              await txn.delete(
                                'subject_blocked_slots',
                                where: 'subject_id=? AND slot_id=?',
                                whereArgs: [subjectId, slot['id']],
                              );
                              if (blocked)
                                await txn.insert('subject_blocked_slots', {
                                  'subject_id': subjectId,
                                  'slot_id': slot['id'],
                                });
                            });
                            if (!mounted) return;
                            setState(() {
                              blockedRows.removeWhere(
                                (r) =>
                                    r['subject_id'] == subjectId &&
                                    r['slot_id'] == slot['id'],
                              );
                              if (blocked)
                                blockedRows.add({
                                  'subject_id': subjectId,
                                  'slot_id': slot['id'],
                                });
                            });
                            widget.onChanged();
                            if (choice == 2) widget.onRepair?.call();
                          } catch (e) {
                            if (context.mounted)
                              showMessage(
                                context,
                                'تعذر حفظ المنع: $e',
                                error: true,
                              );
                          } finally {
                            if (mounted)
                              setState(() => _pendingBlocks.remove(key));
                          }
                        },
                      ),
                      SizedBox(height: 14),
                      Text(
                        'الحد اليومي: ${s['max_daily_lessons']} · الحظر يستبعد الفترة من التوزيع لجميع الصفوف.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: () async {
                            if (!await confirmAction(
                              context,
                              'حذف المادة',
                              'قد يمنع وجود حصص أو متطلبات مرتبطة حذف هذه المادة.',
                            ))
                              return;
                            try {
                              await DatabaseService.instance.remove(
                                'subjects',
                                subjectId,
                              );
                              if (!mounted) return;
                              _reload();
                              widget.onChanged();
                            } catch (e) {
                              if (context.mounted)
                                showMessage(
                                  context,
                                  'تعذر حذف المادة: $e',
                                  error: true,
                                );
                            }
                          },
                          child: Text(
                            'حذف المادة',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
              return Padding(
                key: ValueKey('subject-order-wrap-$subjectId'),
                padding: const EdgeInsets.only(bottom: 9),
                child: DragTarget<int>(
                  onWillAcceptWithDetails: (details) =>
                      details.data != subjectId,
                  onAcceptWithDetails: (details) =>
                      _reorderSubjects(subjects, details.data, subjectId),
                  builder: (context, candidates, rejected) =>
                      LongPressDraggable<int>(
                        data: subjectId,
                        maxSimultaneousDrags: 1,
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(
                            width: MediaQuery.sizeOf(context).width - 48,
                            child: Opacity(
                              opacity: .96,
                              child: JadwaliCard(
                                color: subjectColor.withValues(alpha: .96),
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.menu_book_rounded,
                                    color: Colors.white,
                                  ),
                                  title: Text(
                                    '${s['name']}',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.drag_indicator_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        childWhenDragging: Opacity(opacity: .25, child: card),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: candidates.isNotEmpty
                                ? Border.all(color: subjectColor, width: 2)
                                : null,
                          ),
                          child: card,
                        ),
                      ),
                ),
              );
            }).toList(),
          ),
        ],
      );
    },
  );
}

class _TeachersTab extends StatefulWidget {
  const _TeachersTab({
    required this.onChanged,
    this.onOpenTeacher,
    this.onAvailability,
  });
  final ValueChanged<int>? onAvailability;
  final ValueChanged<int>? onOpenTeacher;
  final VoidCallback onChanged;
  @override
  State<_TeachersTab> createState() => _TeachersTabState();
}

class _TeachersTabState extends State<_TeachersTab> {
  final _expandedTeachers = <int>{};
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  late Future<List<dynamic>> _dataFuture;

  @override
  void didUpdateWidget(covariant _TeachersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Refresh after changes to another school-data screen.
    _dataFuture = _load();
  }

  @override
  void initState() {
    super.initState();
    _dataFuture = _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() => _dataFuture = _load());
  }

  bool _matchesTeacher({
    required Map<String, Object?> teacher,
    required List<String> searchableValues,
  }) {
    final query = _normalizeArabicSearch(_searchQuery);
    if (query.isEmpty) return true;
    final searchable = _normalizeArabicSearch(
      [
        teacher['name']?.toString() ?? '',
        teacher['code']?.toString() ?? '',
        ...searchableValues,
      ].join(' '),
    );
    return searchable.contains(query);
  }

  Future<List<dynamic>> _load() async => Future.wait([
    DatabaseService.instance.rows('teachers', orderBy: 'id'),
    DatabaseService.instance.rows('subjects', orderBy: 'name'),
    DatabaseService.instance.rows('teacher_subjects'),
    DatabaseService.instance.rows('grades', orderBy: 'position'),
    DatabaseService.instance.rows('teacher_grades'),
    DatabaseService.instance.rows('teacher_subject_grades'),
    DatabaseService.instance.entriesDetailed(),
    DatabaseService.instance.rows('teacher_availability'),
    DatabaseService.instance.rows('school_days', orderBy: 'position'),
  ]);

  Future<void> _editTeacher(
    List<Map<String, Object?>> subjects, [
    Map<String, Object?>? teacher,
  ]) => editTeacherData(context, subjects, teacher, () {
    _reload();
    widget.onChanged();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _dataFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return emptyState(
          icon: Icons.error_outline,
          title: 'تعذر تحميل البيانات',
          message: '${snapshot.error}',
        );
      if (!snapshot.hasData && snapshot.connectionState != ConnectionState.done)
        return Center(child: CircularProgressIndicator());
      if (!snapshot.hasData)
        return emptyState(
          icon: Icons.info_outline,
          title: 'لا توجد بيانات',
          message: 'لم تُرجع قاعدة البيانات بيانات لهذا القسم.',
        );
      final teachers = (snapshot.data![0] as List).cast<Map<String, Object?>>();
      final subjects = (snapshot.data![1] as List).cast<Map<String, Object?>>();
      final quals = (snapshot.data![2] as List).cast<Map<String, Object?>>();
      final grades = (snapshot.data![3] as List).cast<Map<String, Object?>>();
      final teacherGradeRows = (snapshot.data![4] as List)
          .cast<Map<String, Object?>>();
      final teacherSubjectGradeRows = (snapshot.data![5] as List)
          .cast<Map<String, Object?>>();
      final availability = (snapshot.data![7] as List)
          .cast<Map<String, Object?>>();
      final schoolDays = (snapshot.data![8] as List)
          .cast<Map<String, Object?>>()
          .where((day) => day['is_active'] != 0)
          .toList();
      final teacherCards = <Widget>[];
      for (final t in teachers) {
        final ids = quals
            .where((q) => q['teacher_id'] == t['id'])
            .map((q) => q['subject_id'])
            .toSet();
        final names = subjects
            .where((s) => ids.contains(s['id']))
            .map((s) => '${s['name']}')
            .join('، ');
        final gradeIds = teacherGradeRows
            .where((r) => r['teacher_id'] == t['id'])
            .map((r) => r['grade_id'])
            .toSet();
        final gradeNames = gradeIds.isEmpty
            ? (teacherSubjectGradeRows.isEmpty
                  ? 'جميع الصفوف (افتراضي)'
                  : 'لم تحدد الصفوف')
            : grades
                  .where((g) => gradeIds.contains(g['id']))
                  .map((g) => displayGradeName(g['name']))
                  .join('، ');
        final subjectGradeSummary = <String>[];
        for (final subjectId in ids) {
          final rows = teacherSubjectGradeRows
              .where(
                (r) =>
                    r['teacher_id'] == t['id'] && r['subject_id'] == subjectId,
              )
              .toList();
          final currentSubjectName = subjects.firstWhere(
            (s) => s['id'] == subjectId,
            orElse: () => {'name': 'مادة'},
          )['name'];
          if (rows.any((r) => r['grade_id'] == 0) ||
              (rows.isEmpty &&
                  teacherSubjectGradeRows.isEmpty &&
                  gradeIds.isEmpty)) {
            subjectGradeSummary.add('$currentSubjectName: جميع الصفوف');
          } else if (rows.isNotEmpty) {
            final allowed = rows.map((r) => r['grade_id']).toSet();
            final namesForSubject = grades
                .where((g) => allowed.contains(g['id']))
                .map((g) => displayGradeName(g['name']))
                .join('، ');
            subjectGradeSummary.add(
              '$currentSubjectName: ${namesForSubject.isEmpty ? 'لا توجد صفوف صالحة' : namesForSubject}',
            );
          } else if (gradeIds.isNotEmpty) {
            final namesForSubject = grades
                .where((g) => gradeIds.contains(g['id']))
                .map((g) => displayGradeName(g['name']))
                .join('، ');
            subjectGradeSummary.add(
              '$currentSubjectName: $namesForSubject (إعداد قديم)',
            );
          } else {
            subjectGradeSummary.add('$currentSubjectName: لم تحدد الصفوف');
          }
        }
        if (!_matchesTeacher(
          teacher: t,
          searchableValues: [
            names,
            gradeNames,
            ...subjectGradeSummary,
            'النصاب ${t['weekly_load']}',
            'يومي ${t['max_daily_lessons']}',
          ],
        ))
          continue;
        final assigned = (snapshot.data![6] as List)
            .cast<Map<String, Object?>>()
            .where((e) => e['teacher_id'] == t['id'])
            .length;
        final color = [
          const Color(0xff6655c8),
          const Color(0xff117971),
          const Color(0xffc75786),
          const Color(0xffd26b24),
          const Color(0xff2075bb),
        ][teacherCards.length % 5];
        final weekly = (t['weekly_load'] as num?)?.toInt() ?? 0;
        final teacherRestrictions = availability
            .where((a) => a['teacher_id'] == t['id'] && a['is_available'] == 0)
            .toList();
        teacherCards.add(
          JadwaliCard(
            key: ValueKey('teacher-card-${t['id']}'),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(23),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 16, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 43,
                        height: 43,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${t['name']}'
                              .split(' ')
                              .where((w) => w.isNotEmpty)
                              .take(2)
                              .map((w) => w[0])
                              .join(),
                          style: TextStyle(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Theme.of(context).colorScheme.onSurface
                                : color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Tooltip(
                          message: 'تفاصيل المعلم وإدارته',
                          child: InkWell(
                            onTap: () => setState(() {
                              final id = t['id'] as int;
                              if (!_expandedTeachers.add(id))
                                _expandedTeachers.remove(id);
                            }),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '${t['name']}',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  names.isEmpty ? 'لم تحدد المواد' : names,
                                  style: Theme.of(context).textTheme.bodySmall,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'تعديل ${t['name']}',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editTeacher(subjects, t),
                      ),
                      if (_expandedTeachers.contains(t['id']))
                        PopupMenuButton<String>(
                          onSelected: (_) async {
                            if (!await confirmAction(
                              context,
                              'حذف المعلم',
                              'قد تصبح حصصه بلا معلم. هل تريد الحذف؟',
                            ))
                              return;
                            try {
                              await DatabaseService.instance.remove(
                                'teachers',
                                t['id'] as int,
                              );
                              _reload();
                              widget.onChanged();
                            } catch (e) {
                              if (context.mounted)
                                showMessage(
                                  context,
                                  'تعذر حذف المعلم: $e',
                                  error: true,
                                );
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('حذف المعلم'),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'النصاب الأسبوعي',
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        '${studioNumber(assigned)} / ${studioNumber(weekly)}',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: weekly == 0
                        ? 0
                        : (assigned / weekly).clamp(0.0, 1.0),
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(10),
                    backgroundColor: previewLine,
                    color: assigned > weekly ? Colors.red.shade400 : color,
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () =>
                              widget.onOpenTeacher?.call(t['id'] as int),
                          icon: const Icon(Glyphs.calendarDays, size: 16),
                          label: const FittedBox(
                            child: Text(
                              'جدول المعلم',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => widget.onAvailability != null
                              ? widget.onAvailability!(t['id'] as int)
                              : _editTeacher(subjects, t),
                          icon: const Icon(Glyphs.calendarCheck2, size: 16),
                          label: FittedBox(
                            child: Text(
                              teacherRestrictions.isEmpty
                                  ? 'الإتاحة'
                                  : '${studioNumber(teacherRestrictions.map((r) => (r['day_id'], r['slot_id'])).toSet().length)} فترات منع',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_expandedTeachers.contains(t['id'])) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            assigned > weekly
                                ? 'النصاب أقل من الحصص الموزعة'
                                : 'حصة موزعة من النصاب',
                            style: TextStyle(
                              fontSize: 10,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          'يومي: ${t['max_daily_lessons']}',
                          style: TextStyle(
                            fontSize: 10,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (schoolDays.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      Text(
                        'إتاحة الأسبوع',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final day in schoolDays)
                            Builder(
                              builder: (context) {
                                final restricted = teacherRestrictions.any(
                                  (rule) => rule['day_id'] == day['id'],
                                );
                                final source = Theme.of(context).colorScheme;
                                final name = '${day['name']}';
                                final description = restricted
                                    ? 'توجد فترات ممنوعة'
                                    : 'متاح';
                                final color = restricted
                                    ? source.tertiary
                                    : source.primary;
                                return Tooltip(
                                  message: '$name · $description',
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: .10),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          restricted
                                              ? Icons.block_outlined
                                              : Icons.check_rounded,
                                          color: color,
                                          size: 9,
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          name,
                                          style: TextStyle(
                                            color: color,
                                            fontSize: 9,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                    ExpansionTile(
                      key: PageStorageKey('teacher-details-${t['id']}'),
                      dense: true,
                      expansionAnimationStyle:
                          InterfaceSettings.instance.design.motion &&
                              !MediaQuery.disableAnimationsOf(context)
                          ? const AnimationStyle(
                              duration: Duration(milliseconds: 140),
                              curve: Curves.easeOut,
                            )
                          : AnimationStyle.noAnimation,
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        'الاختصاص والصفوف والإتاحة',
                        style: TextStyle(fontSize: 11),
                      ),
                      children: [
                        Text(
                          subjectGradeSummary.isEmpty
                              ? gradeNames
                              : subjectGradeSummary.join('\n'),
                          style: TextStyle(fontSize: 11),
                        ),
                        TextButton(
                          onPressed: () => _editTeacher(subjects, t),
                          child: Text('تعديل الاختصاص والإتاحة'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }
      final normalizedQuery = _normalizeArabicSearch(_searchQuery);
      return ListView(
        key: const PageStorageKey('teachers-list'),
        padding: const EdgeInsets.fromLTRB(14, 23, 14, 16),
        children: [
          Text('المعلمون', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          StudioCard(
            tone: StudioTone.blue,
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'فريق التدريس',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => _editTeacher(subjects),
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('إضافة معلم'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _searchQuery = value),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن معلم أو مادة أو صف…',
                    hintStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'مسح البحث',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                    filled: true,
                    fillColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (normalizedQuery.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Text(
                    normalizedQuery.isEmpty
                        ? 'عدد المعلمين: ${teachers.length}'
                        : 'نتائج البحث: ${teacherCards.length} من ${teachers.length}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                    child: Text('عرض الكل'),
                  ),
              ],
            ),
          if (teachers.isEmpty)
            emptyState(
              icon: Icons.co_present_outlined,
              title: 'لا يوجد معلمون بعد',
              message: 'أضف المعلمين وحدد المواد المؤهلين لتدريسها قبل الجدولة التلقائية.',
            ),
          if (teachers.isNotEmpty && teacherCards.isEmpty)
            emptyState(
              icon: Icons.search_off,
              title: 'لا توجد نتائج مطابقة',
              message: 'جرّب كتابة اسم المعلم أو جزء منه، أو رمز المعلم، أو اسم المادة أو الصف.',
            ),
          PreviewGrid(children: teacherCards),
        ],
      );
    },
  );
}

class _RequirementsTab extends StatefulWidget {
  const _RequirementsTab({required this.onChanged, this.navigationGuard});
  final EditorNavigationGuard? navigationGuard;
  final VoidCallback onChanged;
  @override
  State<_RequirementsTab> createState() => _RequirementsTabState();
}

class _RequirementsTabState extends State<_RequirementsTab>
    with AutomaticKeepAliveClientMixin<_RequirementsTab> {
  @override
  bool get wantKeepAlive => true;

  int? _selectedSectionId;
  late Future<List<dynamic>> _dataFuture;
  @override
  void initState() {
    super.initState();
    _dataFuture = _load();
  }

  void _reloadRequirements() => setState(() {
    _dataFuture = _load();
  });

  Future<List<dynamic>> _load() async => Future.wait([
    DatabaseService.instance.sectionsDetailed(),
    DatabaseService.instance.rows('subjects', orderBy: 'name'),
    DatabaseService.instance.requirementsDetailed(),
  ]);

  Future<void> _editRequirement(
    List<Map<String, Object?>> sections,
    List<Map<String, Object?>> subjects,
    int firstSubject,
  ) async {
    int? sectionId = _selectedSectionId ?? sections.firstOrNull?['id'] as int?;
    int? subjectId = firstSubject;
    final requirements = await DatabaseService.instance.requirementsDetailed();
    if (!mounted) return;
    final count = TextEditingController();
    final maxDaily = TextEditingController();
    bool allowSameDay = false;
    void select() {
      final row = requirements
          .where(
            (r) => r['subject_id'] == subjectId && r['section_id'] == sectionId,
          )
          .firstOrNull;
      count.text = '${row?['weekly_lessons'] ?? 0}';
      maxDaily.text = '${row?['max_daily_lessons'] ?? 1}';
      allowSameDay = row?['allow_same_day'] == 1;
    }

    select();
    final ok = await showEditor<bool>(
      context,
      'تعديل تكرار المادة',
      (ctx, update) => formStack([
        labeled(
          'الصف',
          DropdownButtonFormField<int>(
            initialValue: sectionId,
            isExpanded: true,
            items: [
              for (final g in sections)
                DropdownMenuItem(
                  value: g['id'] as int,
                  child: Text(
                    "${displayGradeName(g['grade_name'])} / ${g['section_name']}",
                  ),
                ),
            ],
            onChanged: (v) => update(() {
              sectionId = v;
              select();
            }),
          ),
        ),
        labeled(
          'المادة',
          DropdownButtonFormField<int>(
            initialValue: subjectId,
            isExpanded: true,
            items: [
              for (final m in subjects)
                DropdownMenuItem(
                  value: m['id'] as int,
                  child: Text("${m['name']}"),
                ),
            ],
            onChanged: (v) => update(() {
              subjectId = v;
              select();
            }),
          ),
        ),
        editField('أقصى عدد يومي للمادة', maxDaily, number: true),
        sheetNote(
          ctx,
          'القيمة ١ تمنع التكرار الاعتيادي. يخضع الاستكمال في السادسة أو السابعة لحدود الصف وقيود المدرسة.',
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'السماح بتكرار المادة في اليوم',
            style: TextStyle(fontSize: 13),
          ),
          value: allowSameDay,
          onChanged: (v) => update(() => allowSameDay = v),
        ),
        editField('عدد الحصص الأسبوعية المطلوبة', count, number: true),
        sheetAction('حفظ', () => Navigator.pop(ctx, true)),
      ]),
    );
    if (ok != true || sectionId == null || subjectId == null || !mounted)
      return;
    final existing = requirements
        .where(
          (r) => r['subject_id'] == subjectId && r['section_id'] == sectionId,
        )
        .firstOrNull;
    final values = {
      'section_id': sectionId,
      'subject_id': subjectId,
      'weekly_lessons': (int.tryParse(count.text) ?? 0).clamp(0, 60),
      'max_daily_lessons': (int.tryParse(maxDaily.text) ?? 2).clamp(1, 10),
      'allow_same_day': allowSameDay ? 1 : 0,
    };
    try {
      if (existing == null) {
        final db = await DatabaseService.instance.database;
        final old = await db.query(
          'section_subject_requirements',
          where: 'section_id=? AND subject_id=?',
          whereArgs: [sectionId, subjectId],
          limit: 1,
        );
        if (old.isEmpty)
          await DatabaseService.instance.add(
            'section_subject_requirements',
            values,
          );
        else
          await DatabaseService.instance.edit(
            'section_subject_requirements',
            old.first['id'] as int,
            values,
          );
      } else {
        await DatabaseService.instance.edit(
          'section_subject_requirements',
          existing['id'] as int,
          values,
        );
      }
      _reloadRequirements();
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, 'تعذر حفظ المتطلبات: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<dynamic>>(
      future: _dataFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return emptyState(
            icon: Icons.error_outline,
            title: 'تعذر تحميل البيانات',
            message: '${snapshot.error}',
          );
        if (snapshot.connectionState != ConnectionState.done)
          return Center(child: CircularProgressIndicator());
        if (!snapshot.hasData)
          return emptyState(
            icon: Icons.info_outline,
            title: 'لا توجد بيانات',
            message: 'لم تُرجع قاعدة البيانات بيانات لهذا القسم.',
          );
        final sections = (snapshot.data![0] as List)
            .cast<Map<String, Object?>>();
        final subjects = (snapshot.data![1] as List)
            .cast<Map<String, Object?>>();
        final requirements = (snapshot.data![2] as List)
            .cast<Map<String, Object?>>();
        return RequirementsMatrix(
          navigationGuard: widget.navigationGuard,
          sections: sections,
          subjects: subjects,
          requirements: requirements,
          onChanged: () {
            _reloadRequirements();
            widget.onChanged();
          },
          onRules: (section, subject, existing) async {
            _selectedSectionId = section['id'] as int;
            await _editRequirement(sections, subjects, subject['id'] as int);
            if (mounted) {
              _reloadRequirements();
              widget.onChanged();
            }
          },
        );
      },
    );
  }
}

class _SettingsTab extends StatefulWidget {
  const _SettingsTab({required this.onChanged});
  final VoidCallback onChanged;
  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab> {
  final _school = TextEditingController();
  final _directorate = TextEditingController();
  final _stage = TextEditingController();
  bool _settingsLoaded = false;
  Future<List<dynamic>> _load() async => Future.wait([
    DatabaseService.instance.getSettings(),
    DatabaseService.instance.rows('academic_years', orderBy: 'created_at DESC'),
    DatabaseService.instance.rows('school_days', orderBy: 'position'),
    DatabaseService.instance.rows('time_slots', orderBy: 'position'),
  ]);

  Future<void> _saveSettings() async {
    await DatabaseService.instance.saveSettings({
      'school_name': _school.text.trim().isEmpty
          ? 'مدرستي'
          : _school.text.trim(),
      'directorate': _directorate.text.trim(),
      'stage': _stage.text.trim(),
    });
    if (mounted) showMessage(context, 'تم حفظ إعدادات المدرسة.');
    widget.onChanged();
    setState(() {});
  }

  Future<void> _addYear() async {
    final name = TextEditingController(
      text: '${DateTime.now().year}-${DateTime.now().year + 1}',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('عام دراسي جديد'),
        content: TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'اسم العام الدراسي'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('إنشاء'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      final id = await DatabaseService.instance.add('academic_years', {
        'name': name.text.trim(),
        'is_active': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      await DatabaseService.instance.setActiveYear(id);
      if (mounted)
        showMessage(
          context,
          'تم إنشاء العام وتفعيله مع الاحتفاظ بالأعوام السابقة.',
        );
      setState(() {});
      widget.onChanged();
    } catch (e) {
      if (mounted)
        showMessage(
          context,
          'تعذر إنشاء العام؛ تحقق من عدم تكرار الاسم. $e',
          error: true,
        );
    }
  }

  Future<void> _editSlot([Map<String, Object?>? slot]) async {
    final name = TextEditingController(
      text: slot?['name']?.toString() ?? 'الحصة الجديدة',
    );
    final start = TextEditingController(
      text: slot?['start_time']?.toString() ?? '12:00',
    );
    final end = TextEditingController(
      text: slot?['end_time']?.toString() ?? '12:45',
    );
    String kind = slot?['kind']?.toString() ?? 'lesson';
    final available = (slot?['is_available'] as int? ?? 1) == 1;

    final ok = await showEditor<bool>(
      context,
      slot == null ? 'إضافة فترة' : 'تعديل الفترة',
      (ctx, update) {
        Widget time(String label, TextEditingController field) => labeled(
          label,
          TextField(
            controller: field,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
              suffixIcon: IconButton(
                tooltip: label,
                icon: const Icon(Icons.schedule),
                onPressed: () async {
                  final pair = field.text.split(':');
                  final next = await showTimePicker(
                    context: ctx,
                    initialTime: TimeOfDay(
                      hour: (int.tryParse(pair.first) ?? 8).clamp(0, 23),
                      minute: (int.tryParse(pair.last) ?? 0).clamp(0, 59),
                    ),
                  );
                  if (next != null && ctx.mounted)
                    field.text =
                        '${next.hour.toString().padLeft(2, '0')}:${next.minute.toString().padLeft(2, '0')}';
                },
              ),
            ),
          ),
        );
        return formStack([
          labeled(
            'نوع الفترة',
            DropdownButtonFormField<String>(
              initialValue: kind,
              isExpanded: true,
              items: [
                for (final e in const {
                  'lesson': 'حصة دراسية',
                  'break': 'استراحة',
                  'activity': 'نشاط',
                  'unavailable': 'غير متاحة',
                }.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => update(() => kind = v ?? kind),
            ),
          ),
          time('البداية', start),
          time('النهاية', end),
          editField('اسم الفترة', name),
          sheetAction('حفظ', () => Navigator.pop(ctx, true)),
        ]);
      },
    );
    if (ok != true) return;
    final timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (!timePattern.hasMatch(start.text) ||
        !timePattern.hasMatch(end.text) ||
        start.text.compareTo(end.text) >= 0 ||
        name.text.trim().isEmpty) {
      if (mounted)
        showMessage(
          context,
          'تحقق من اسم الفترة والوقت بصيغة HH:MM وأن النهاية بعد البداية.',
          error: true,
        );
      return;
    }
    try {
      final values = {
        'name': name.text.trim(),
        'start_time': start.text,
        'end_time': end.text,
        'kind': kind,
        'is_available': kind == 'lesson' ? (available ? 1 : 0) : 0,
        'position': slot?['position'] ?? 99,
      };
      if (slot == null)
        await DatabaseService.instance.add('time_slots', values);
      else
        await DatabaseService.instance.edit(
          'time_slots',
          slot['id'] as int,
          values,
        );
      setState(() {});
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, 'تعذر حفظ الفترة: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _load(),
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return emptyState(
          icon: Icons.error_outline,
          title: 'تعذر تحميل البيانات',
          message: '${snapshot.error}',
        );
      if (snapshot.connectionState != ConnectionState.done)
        return Center(child: CircularProgressIndicator());
      if (!snapshot.hasData)
        return emptyState(
          icon: Icons.info_outline,
          title: 'لا توجد بيانات',
          message: 'لم تُرجع قاعدة البيانات بيانات لهذا القسم.',
        );
      final settings = (snapshot.data![0] as Map).cast<String, Object?>();
      final years = (snapshot.data![1] as List).cast<Map<String, Object?>>();
      final days = (snapshot.data![2] as List).cast<Map<String, Object?>>();
      final slots = (snapshot.data![3] as List).cast<Map<String, Object?>>();
      if (!_settingsLoaded) {
        _school.text = settings['school_name']?.toString() ?? 'مدرستي';
        _directorate.text = settings['directorate']?.toString() ?? '';
        _stage.text = settings['stage']?.toString() ?? 'الابتدائية';
        _settingsLoaded = true;
      }
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'المدرسة وأوقات الدوام',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 18),
          StudioCard(
            tone: StudioTone.blue,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Glyphs.school),
                    SizedBox(width: 8),
                    Text(
                      'بيانات المدرسة',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('اسم المدرسة'),
                const SizedBox(height: 6),
                TextField(controller: _school),
                const SizedBox(height: 12),
                const Text('العام الدراسي'),
                const SizedBox(height: 6),
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(13),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: const Border(),
                    title: Text(
                      studioNumber(
                        years
                                .where((y) => y['is_active'] == 1)
                                .firstOrNull?['name'] ??
                            'اختر العام',
                      ),
                      style: const TextStyle(fontSize: 14),
                    ),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'الأعوام الدراسية',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _addYear,
                            icon: const Icon(
                              Icons.add_circle,
                              color: Color(0xFF6655BE),
                            ),
                          ),
                        ],
                      ),
                      RadioGroup<int>(
                        groupValue:
                            years
                                .where((year) => year['is_active'] == 1)
                                .isEmpty
                            ? null
                            : years.firstWhere(
                                    (year) => year['is_active'] == 1,
                                  )['id']
                                  as int,
                        onChanged: (id) async {
                          if (id != null) {
                            await DatabaseService.instance.setActiveYear(id);
                            if (!mounted) return;
                            setState(() {});
                            widget.onChanged();
                          }
                        },
                        child: Column(
                          children: years
                              .map(
                                (year) => JadwaliCard(
                                  child: RadioListTile<int>(
                                    value: year['id'] as int,
                                    title: Text('${year['name']}'),
                                    subtitle: Text(
                                      year['is_active'] == 1
                                          ? 'العام النشط'
                                          : 'أرشيف عام سابق',
                                    ),
                                    secondary: year['is_active'] == 1
                                        ? const Icon(
                                            Icons.check_circle,
                                            color: Color(0xFF16845B),
                                          )
                                        : null,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text('أيام الدوام'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: days
                      .map(
                        (day) => FilterChip(
                          showCheckmark: false,
                          label: Text(
                            '${day['name']}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          side: BorderSide(
                            color: day['is_active'] == 1
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                          ),
                          labelStyle: TextStyle(
                            color: day['is_active'] == 1
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          selected: day['is_active'] == 1,
                          onSelected: (v) async {
                            if (!v) {
                              final version = await DatabaseService.instance
                                  .activeVersionId(
                                    await DatabaseService.instance
                                        .activeYearId(),
                                  );
                              final entries = await DatabaseService.instance
                                  .entriesDetailed(versionId: version);
                              final related = entries
                                  .where((e) => e['day_id'] == day['id'])
                                  .length;
                              if (related > 0 &&
                                  !await confirmAction(
                                    context,
                                    'تعطيل يوم يحتوي حصصاً',
                                    'يوجد $related حصة في هذا اليوم. سيظل الجدول محفوظاً لكنه سيظهر كتعارض يحتاج مراجعة. متابعة؟',
                                  ))
                                return;
                            }
                            await DatabaseService.instance.edit(
                              'school_days',
                              day['id'] as int,
                              {'is_active': v ? 1 : 0},
                            );
                            setState(() {});
                            widget.onChanged();
                          },
                        ),
                      )
                      .toList(),
                ),
                ExpansionTile(
                  title: const Text(
                    'المديرية والمرحلة الدراسية',
                    style: TextStyle(fontSize: 12),
                  ),
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  children: [
                    SizedBox(height: 10),
                    TextField(
                      controller: _directorate,
                      decoration: const InputDecoration(
                        labelText: 'المديرية أو الإدارة (اختياري)',
                      ),
                    ),
                    SizedBox(height: 10),
                    TextField(
                      controller: _stage,
                      decoration: const InputDecoration(
                        labelText: 'المرحلة الدراسية',
                      ),
                    ),
                    SizedBox(height: 12),
                  ],
                ),
                FilledButton.icon(
                  onPressed: _saveSettings,
                  icon: const Icon(Glyphs.check),
                  label: const Text('حفظ إعدادات المدرسة'),
                ),
              ],
            ),
          ),
          SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'أوقات الحصص والاستراحات',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: () => _editSlot(),
                icon: const Icon(Icons.add_circle, color: Color(0xFF6655BE)),
              ),
            ],
          ),
          ...slots.map(
            (slot) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: JadwaliCard(
                child: ListTile(
                  leading: Icon(
                    slot['kind'] == 'lesson'
                        ? Icons.access_time
                        : Icons.coffee_outlined,
                    color: slot['kind'] == 'lesson'
                        ? const Color(0xFF6655BE)
                        : Colors.orange,
                  ),
                  title: Text('${slot['name']}'),
                  subtitle: Text(
                    '${slot['start_time']} – ${slot['end_time']} • ${_kindLabel('${slot['kind']}')}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'edit') _editSlot(slot);
                      if (v == 'delete' &&
                          await confirmAction(
                            context,
                            'حذف الفترة',
                            'إذا كانت الفترة مستخدمة في الجدول فلن يتم حذفها.',
                          )) {
                        try {
                          await DatabaseService.instance.remove(
                            'time_slots',
                            slot['id'] as int,
                          );
                          setState(() {});
                        } catch (e) {
                          if (context.mounted)
                            showMessage(
                              context,
                              'تعذر حذف الفترة المرتبطة بجدول: $e',
                              error: true,
                            );
                        }
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('تعديل')),
                      PopupMenuItem(value: 'delete', child: Text('حذف')),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 8),
          Text(
            'ملاحظة: عند تعطيل يوم يحتوي حصصاً، لا تُحذف الحصص تلقائياً حفاظاً على بيانات الجدول.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    },
  );

  String _kindLabel(String kind) => switch (kind) {
    'lesson' => 'حصة دراسية',
    'break' => 'استراحة',
    'activity' => 'نشاط',
    _ => 'غير متاحة',
  };
}

Future<void> editTeacherData(
  BuildContext context,
  List<Map<String, Object?>> subjects,
  Map<String, Object?>? teacher,
  VoidCallback onSaved,
) async {
  final name = TextEditingController(text: teacher?['name']?.toString() ?? '');
  final code = TextEditingController(text: teacher?['code']?.toString() ?? '');
  final weekly = TextEditingController(
    text: '${teacher?['weekly_load'] ?? 24}',
  );
  final daily = TextEditingController(
    text: '${teacher?['max_daily_lessons'] ?? 6}',
  );
  final consecutive = TextEditingController(
    text: '${teacher?['max_consecutive_lessons'] ?? 4}',
  );
  final dbService = DatabaseService.instance;
  final qualificationRows = await dbService.rows('teacher_subjects');
  final grades = await dbService.rows('grades', orderBy: 'position');
  final teacherGradeRows = await dbService.rows('teacher_grades');
  final subjectGradeRows = await dbService.rows('teacher_subject_grades');
  final selected = <int>{
    for (final q in qualificationRows)
      if (teacher != null && q['teacher_id'] == teacher['id'])
        q['subject_id'] as int,
  };
  final selectedGradeIds = <int>{
    for (final row in teacherGradeRows)
      if (teacher != null && row['teacher_id'] == teacher['id'])
        row['grade_id'] as int,
  };
  final gradesBySubject = <int, Set<int>>{};
  final allGradesBySubject = <int>{};
  for (final subjectId in selected) {
    final rows = subjectGradeRows
        .where(
          (r) =>
              r['teacher_id'] == teacher?['id'] && r['subject_id'] == subjectId,
        )
        .toList();
    if (rows.any((r) => r['grade_id'] == 0)) {
      // لا نعرض «جميع الصفوف» إلا إذا كانت الصلاحية العامة محفوظة صراحة.
      allGradesBySubject.add(subjectId);
    } else if (rows.isNotEmpty) {
      gradesBySubject[subjectId] = rows
          .map((r) => r['grade_id'] as int)
          .toSet();
    } else if (selectedGradeIds.isNotEmpty) {
      // توافق: استخدم صلاحيات الصفوف القديمة كاختيار مبدئي لهذه المادة.
      gradesBySubject[subjectId] = Set<int>.from(selectedGradeIds);
    } else if (subjectGradeRows.isEmpty) {
      // في قاعدة قديمة لا تحتوي أي قواعد حديثة، نحافظ على السلوك السابق.
      allGradesBySubject.add(subjectId);
    } else {
      // توجد قواعد حديثة في قاعدة البيانات لكن هذه المادة بلا قاعدة لهذا المعلم؛
      // لا نحول غياب البيانات إلى إذن شامل، بل نطلب تحديد الصفوف صراحة.
      gradesBySubject[subjectId] = <int>{};
    }
  }
  // توافق مع النسخ السابقة: تستخدم قيود الصفوف العامة القديمة كاختيار مبدئي؛
  // إذا لم توجد قيود قديمة أو حديثة، يظل السلوك القديم متاحاً لهذه القاعدة فقط.

  if (!context.mounted) return;
  final expanded = {...selected};
  final result = await showEditor<bool>(
    context,
    teacher == null ? 'إضافة معلم' : 'تعديل بيانات المعلم',
    (ctx, update) {
      Widget subjectRow(Map<String, Object?> subject) {
        final id = subject['id'] as int;
        final all = allGradesBySubject.contains(id);
        final open = expanded.contains(id);
        final chosen = gradesBySubject.putIfAbsent(id, () => <int>{});
        void change(int grade, bool checked) => update(() {
          if (all) {
            allGradesBySubject.remove(id);
            chosen.addAll(grades.map((g) => g['id'] as int));
          }
          checked ? chosen.add(grade) : chosen.remove(grade);
          chosen.isEmpty ? selected.remove(id) : selected.add(id);
        });
        Widget choice(
          String label,
          bool checked,
          ValueChanged<bool> toggle,
          Key key,
        ) => InkWell(
          key: key,
          onTap: () => toggle(!checked),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                value: checked,
                onChanged: (v) => toggle(v == true),
              ),
              Flexible(
                child: Text(label, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        );
        return formStack([
          Semantics(
            expanded: open,
            child: InkWell(
              key: ValueKey('teacher-subject-$id'),
              onTap: () => update(() {
                open ? expanded.remove(id) : expanded.add(id);
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Icon(
                      open ? Icons.arrow_drop_down : Icons.arrow_left,
                      size: 19,
                    ),
                    Expanded(
                      child: Text(
                        '${subject['name']}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            Wrap(
              spacing: 5,
              runSpacing: 3,
              children: [
                for (final g in grades)
                  choice(
                    displayGradeName(g['name']),
                    all || chosen.contains(g['id']),
                    (v) => change(g['id'] as int, v),
                    ValueKey("grade-$id-${g['id']}"),
                  ),
                choice(
                  'جميع الصفوف',
                  all,
                  (v) => update(() {
                    if (v) {
                      selected.add(id);
                      allGradesBySubject.add(id);
                    } else {
                      allGradesBySubject.remove(id);
                      if (chosen.isEmpty) selected.remove(id);
                    }
                  }),
                  ValueKey('all-grades-$id'),
                ),
              ],
            ),
        ], gap: 1);
      }

      return formStack([
        editField('اسم المعلم الكامل', name),
        pair(
          editField('النصاب الأسبوعي', weekly, number: true),
          editField('الحد اليومي', daily, number: true),
        ),
        editField('أقصى حصص متتالية', consecutive, number: true),
        const Text(
          'المواد والصفوف المسموحة',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        formStack(subjects.map(subjectRow).toList(), gap: 0),
        ExpansionTile(
          title: const Text('الرمز (اختياري)', style: TextStyle(fontSize: 13)),
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: code.text.isNotEmpty,
          children: [TextField(controller: code)],
        ),
        sheetAction('حفظ المعلم', () => Navigator.pop(ctx, true)),
      ]);
    },
  );
  if (result != true) return;
  if (name.text.trim().isEmpty) {
    if (context.mounted) showMessage(context, 'اسم المعلم مطلوب.', error: true);
    return;
  }
  if (selected.any(
    (id) =>
        !allGradesBySubject.contains(id) &&
        (gradesBySubject[id]?.isEmpty ?? true),
  )) {
    if (context.mounted)
      showMessage(
        context,
        'لكل مادة اختر جميع الصفوف أو صفاً واحداً على الأقل.',
        error: true,
      );
    return;
  }
  final values = {
    'name': name.text.trim(),
    'code': code.text.trim(),
    'weekly_load': int.tryParse(weekly.text) ?? 24,
    'max_daily_lessons': int.tryParse(daily.text) ?? 6,
    'max_consecutive_lessons': int.tryParse(consecutive.text) ?? 4,
    'notes': teacher?['notes'] ?? '',
  };
  try {
    final db = await dbService.database;
    await db.transaction((txn) async {
      int id;
      if (teacher == null) {
        id = await txn.insert('teachers', values);
      } else {
        id = teacher['id'] as int;
        await txn.update('teachers', values, where: 'id=?', whereArgs: [id]);
      }
      await txn.delete(
        'teacher_subjects',
        where: 'teacher_id=?',
        whereArgs: [id],
      );
      for (final subjectId in selected) {
        await txn.insert('teacher_subjects', {
          'teacher_id': id,
          'subject_id': subjectId,
        });
      }
      await txn.delete(
        'teacher_grades',
        where: 'teacher_id=?',
        whereArgs: [id],
      );
      await txn.delete(
        'teacher_subject_grades',
        where: 'teacher_id=?',
        whereArgs: [id],
      );
      for (final subjectId in selected) {
        if (allGradesBySubject.contains(subjectId)) {
          await txn.insert('teacher_subject_grades', {
            'teacher_id': id,
            'subject_id': subjectId,
            'grade_id': 0,
          });
        } else {
          for (final gradeId in gradesBySubject[subjectId] ?? <int>{}) {
            await txn.insert('teacher_subject_grades', {
              'teacher_id': id,
              'subject_id': subjectId,
              'grade_id': gradeId,
            });
          }
        }
      }
    });
    if (context.mounted) onSaved();
  } catch (e) {
    if (context.mounted)
      showMessage(context, 'تعذر حفظ بيانات المعلم: $e', error: true);
  }
}

Future<void> editSubjectData(
  BuildContext context,
  Map<String, Object?>? item,
  VoidCallback onSaved,
  VoidCallback? onRepair,
) async {
  final name = TextEditingController(text: item?['name']?.toString() ?? '');
  final code = TextEditingController(text: item?['code']?.toString() ?? '');
  final daily = TextEditingController(
    text: '${item?['max_daily_lessons'] ?? 2}',
  );
  var morningPriority = (item?['morning_priority'] as num?)?.toInt() ?? 1;
  final dbService = DatabaseService.instance;
  final slots = (await dbService.rows(
    'time_slots',
    orderBy: 'position',
  )).where((slot) => slot['kind'] == 'lesson').toList();
  final blockedRows = item == null
      ? <Map<String, Object?>>[]
      : await dbService.rows('subject_blocked_slots');
  final selectedBlockedSlots = <int>{
    for (final row in blockedRows)
      if (item != null && row['subject_id'] == item['id'])
        row['slot_id'] as int,
  };

  if (!context.mounted) return;
  final settings = InterfaceSettings.instance;
  final id = item?['id'] as int?;
  Color? picked;
  final color = id == null
      ? const Color(0xffdfe6ff)
      : settings.studio.subjectColors[id] ?? studioSubject(id, name.text).$2;
  final ok = await showEditor<bool>(
    context,
    item == null ? 'إضافة مادة' : 'تعديل المادة وقيودها',
    (ctx, update) => formStack([
      editField('المادة', name),
      pair(
        editField('الاسم المختصر', code),
        labeled(
          'اللون',
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.all(7),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              final next = await pickDesignColor(
                ctx,
                'لون المادة',
                picked ?? color,
              );
              if (next != null && ctx.mounted) update(() => picked = next);
            },
            child: Container(
              height: 30,
              decoration: BoxDecoration(
                color: picked ?? color,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ),
      editField('الحد اليومي للشعبة', daily, number: true),
      labeled(
        'أولوية الفترات المبكرة',
        DropdownButtonFormField<int>(
          initialValue: morningPriority,
          isExpanded: true,
          items: [
            for (final v in ['مرنة', 'متوسطة', 'مرتفعة'].indexed)
              DropdownMenuItem(value: v.$1 + 1, child: Text(v.$2)),
          ],
          onChanged: (v) {
            if (v != null) update(() => morningPriority = v);
          },
        ),
      ),
      labeled(
        'الحصص الممنوعة',
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            if (slots.isEmpty)
              const Text('أضف الفترات من إعدادات المدرسة أولًا'),
            for (final (index, slot) in slots.indexed)
              FilterChip(
                tooltip: '${slot['name']}',
                label: Text(studioNumber(index + 1)),
                showCheckmark: false,
                selected: selectedBlockedSlots.contains(slot['id']),
                onSelected: (v) => update(() {
                  v
                      ? selectedBlockedSlots.add(slot['id'] as int)
                      : selectedBlockedSlots.remove(slot['id']);
                }),
              ),
          ],
        ),
      ),
      sheetAction('حفظ المادة', () => Navigator.pop(ctx, true)),
    ]),
  );
  if (ok != true) return;
  if (name.text.trim().isEmpty) {
    if (context.mounted) showMessage(context, 'اسم المادة مطلوب.', error: true);
    return;
  }
  var impactChoice = 1;
  if (item != null) {
    final oldBlocks = blockedRows
        .where((e) => e['subject_id'] == item['id'])
        .map((e) => e['slot_id'] as int)
        .toSet();
    if (!context.mounted) return;
    impactChoice = await previewSubjectBlockImpact(
      context,
      item['id'] as int,
      selectedBlockedSlots.difference(oldBlocks),
      canRepair: onRepair != null,
    );
    if (impactChoice == 0 || !context.mounted) return;
  }
  final values = {
    'name': name.text.trim(),
    'code': code.text.trim(),
    'max_daily_lessons': int.tryParse(daily.text) ?? 2,
    'morning_priority': morningPriority,
  };
  try {
    final db = await dbService.database;
    late int subjectId;
    await db.transaction((txn) async {
      if (item == null) {
        subjectId = await txn.insert('subjects', {
          ...values,
          'color': 4280391411,
          'allow_same_day': 0,
        });
      } else {
        subjectId = item['id'] as int;
        await txn.update(
          'subjects',
          values,
          where: 'id=?',
          whereArgs: [subjectId],
        );
      }
      await txn.delete(
        'subject_blocked_slots',
        where: 'subject_id=?',
        whereArgs: [subjectId],
      );
      for (final slotId in selectedBlockedSlots) {
        await txn.insert('subject_blocked_slots', {
          'subject_id': subjectId,
          'slot_id': slotId,
        });
      }
    });
    await dbService.log(
      item == null ? 'إضافة' : 'تعديل',
      'subjects',
      subjectId,
      'تحديث بيانات المادة والفترات الممنوعة: ${selectedBlockedSlots.length}',
    );
    if (picked != null) {
      settings.studio.subjectColors[subjectId] = picked!;
      await settings.save();
    }
    if (!context.mounted) return;
    onSaved();
    if (impactChoice == 2) onRepair?.call();
  } catch (e) {
    if (context.mounted)
      showMessage(
        context,
        'تعذر حفظ المادة؛ ربما يوجد اسم مكرر. $e',
        error: true,
      );
  }
}
