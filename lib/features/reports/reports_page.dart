import 'load_report_preview.dart';
import '../../services/load_report.dart';
import '../../services/load_report_pdf.dart';
import '../../core/editor_sheet.dart';
import '../../services/schedule_comparison_service.dart';

import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/ui_helpers.dart';
import '../../core/glyphs.dart';
import '../../core/studio_cards.dart';
import '../../core/studio_widgets.dart';
import '../../core/interface_settings.dart';
import '../../services/card_timetable_report.dart';
import '../../data/database_service.dart';
import '../../services/file_save_service.dart';
import '../../services/pdf_report_service.dart';
import '../../services/reference_office_service.dart';
import '../../services/reference_timetable_layout.dart';
import '../../services/teacher_workload_service.dart';
import '../../services/lesson_swap_service.dart';
import '../../services/workload_report_palette.dart';
import '../../core/timetable_palette.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    this.onChanged,
    this.openSchoolPreview = false,
    this.schoolPreviewRequest,
  });
  final VoidCallback? onChanged;
  final bool openSchoolPreview;
  final int? schoolPreviewRequest;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late Future<Map<String, Object?>> _future;
  final _number = TextEditingController(text: '1');
  final _date = TextEditingController();
  final _manager = TextEditingController();
  String _kind = 'timetable', _scope = 'school', _orientation = 'landscape';
  String _paper = 'A3';
  int? _sectionId, _teacherId;
  final _scroll = ScrollController();
  final _exportKey = GlobalKey();
  final _horizontalScrolls = <(int, int), _ReportHorizontalScroll>{};
  late bool _showFullSchool =
      widget.openSchoolPreview || widget.schoolPreviewRequest != null;
  bool _template = true, _busy = false;
  int _schoolModel = 1;
  int _schoolWeeks = 1;
  bool get _studioSchool => _schoolModel == 2;
  String _format = 'pdf';
  static const _formats = [
    ('PDF', 'pdf', Icons.picture_as_pdf_outlined, StudioTone.rose),
    ('Word', 'docx', Icons.description_outlined, StudioTone.blue),
    ('Excel', 'xlsx', Icons.grid_on_outlined, StudioTone.teal),
    ('CSV', 'csv', Icons.table_rows_outlined, StudioTone.teal),
  ];
  Map<String, Object?>? _swapFirst;
  bool _reportUndoAvailable = false;
  Map<String, Object?>? _swapDataSnapshot;
  Object? _swapSourceId;
  Map<Object?, String?> _swapReasons = const {};

  Map<Object?, String?> _reportSwapReasons(Map<String, Object?> data) {
    final first = _swapFirst;
    if (first == null) return const {};
    if (!identical(data, _swapDataSnapshot) || _swapSourceId != first['id']) {
      _swapDataSnapshot = data;
      _swapSourceId = first['id'];
      _swapReasons = const LessonSwapService().targetReasons(data, first);
    }
    return _swapReasons;
  }

  Future<void> _tapReportLesson(
    Map<String, Object?> entry,
    Map<String, Object?> data,
  ) async {
    if (_busy) return;
    if (_swapFirst == null) {
      if (entry['is_locked'] == 1) {
        showMessage(
          context,
          'هذه الحصة مقفلة. افتح قفلها من صفحة الجدول أولاً.',
        );
        return;
      }
      setState(() => _swapFirst = Map.from(entry));
      if (!_reportSwapReasons(data).values.contains(null)) {
        showMessage(context, 'لا توجد حصص متاحة للتبديل');
      }
      return;
    }
    if (_swapFirst!['id'] == entry['id']) {
      setState(() => _swapFirst = null);
      return;
    }
    var committed = false;
    Map<String, Object?>? suggested;
    setState(() => _busy = true);
    try {
      await DatabaseService.instance.swapLessons(
        yearId: data['yearId'] as int,
        first: _swapFirst!,
        second: Map.from(entry),
      );
      committed = true;
      final updated = await _load();
      if (!mounted) return;
      setState(() {
        _swapFirst = null;
        _reportUndoAvailable = true;
        _future = SynchronousFuture(updated);
      });
      widget.onChanged?.call();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(
              'تم تبديل الحصتين وتحديث التقرير والجدول النشط.',
            ),
            action: SnackBarAction(label: 'تراجع', onPressed: _undoReportSwap),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      if (committed) {
        setState(() {
          _swapFirst = null;
          _reportUndoAvailable = true;
          _future = _load();
        });
        widget.onChanged?.call();
        showMessage(
          context,
          'تم حفظ التبديل؛ حدّث معاينة التقرير لإظهار التغيير.',
        );
        return;
      }
      setState(() => _busy = false);
      final alternatives = const LessonSwapService().safeAlternatives(
        data,
        _swapFirst!,
      );
      suggested = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('هذا التبديل غير متاح'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${error is StateError ? error.message : error}'),
                  const SizedBox(height: 7),
                  const Text('لم تتغير الحصص ولا التقرير.'),
                  if (alternatives.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'بدائل صالحة من الشعبة نفسها:',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    for (final entry in alternatives)
                      ListTile(
                        leading: const Icon(Icons.swap_horiz),
                        title: Text('${entry['subject_name'] ?? 'مادة'}'),
                        subtitle: Text(
                          '${entry['day_name'] ?? ''} · ${entry['slot_name'] ?? ''}',
                        ),
                        onTap: () => Navigator.pop(ctx, entry),
                      ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'لا توجد بدائل مباشرة آمنة. افتح صفحة الإصلاح الذكي.',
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
      if (mounted) setState(() => _busy = false);
    }
    if (suggested != null && mounted) {
      await _tapReportLesson(suggested, data);
    }
  }

  Future<void> _undoReportSwap() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await DatabaseService.instance.undoLastManualEdit();
      final updated = await _load();
      if (!mounted) return;
      setState(() {
        _swapFirst = null;
        _reportUndoAvailable = false;
        _future = SynchronousFuture(updated);
      });
      widget.onChanged?.call();
      showMessage(context, 'أُعيدت الحصتان في الجدول والتقرير.');
    } catch (error) {
      if (mounted)
        showMessage(
          context,
          'تعذر التراجع: ${error is StateError ? error.message : error}',
          error: true,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _reportSwapControls() => Container(
    key: const ValueKey('report-swap-controls'),
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer
          .withValues(alpha: .35),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _swapFirst == null
              ? 'اختر حصة لعرض تفاصيلها، ثم حصة أخرى من الشعبة نفسها للتبديل.'
              : '${_swapFirst!['subject_name']} · ${_swapFirst!['day_name']} · ${_swapFirst!['slot_name']}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        if (_swapFirst != null) const SizedBox(height: 4),
        if (_swapFirst != null)
          const Text(
            'البنفسجي للحصة المختارة، والأخضر للخانات المتاحة للتبديل داخل الشعبة. اضغط حصة أخرى لمعرفة القيد الذي يمنعها.',
            style: TextStyle(fontSize: 11),
          ),
        Wrap(
          spacing: 8,
          children: [
            if (_swapFirst != null)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _swapFirst = null),
                child: const Text('إلغاء الاختيار'),
              ),
            if (_reportUndoAvailable)
              TextButton.icon(
                key: const ValueKey('report-undo'),
                onPressed: _busy ? null : _undoReportSwap,
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('تراجع عن التبديل'),
              ),
          ],
        ),
      ],
    ),
  );
  static const _types = {
    'timetable': 'جدول الحصص',
    'workload': 'نصاب المعلمين',
    'requirements': 'الحصص المطلوبة',
    'subject_load': 'النصاب لكل صف ومادة',
  };

  @override
  void initState() {
    super.initState();
    _future = _load();
    _loadPreferences();
  }

  @override
  void didUpdateWidget(covariant ReportsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final request = widget.schoolPreviewRequest;
    if (request != null && request != oldWidget.schoolPreviewRequest) {
      _kind = 'timetable';
      _scope = 'school';
      _showFullSchool = true;
      _swapFirst = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.schoolPreviewRequest == request &&
            _scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
    }
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _manager.text = prefs.getString('report_manager') ?? '';
      final now = DateTime.now();
      _date.text =
          prefs.getString('report_effective_date') ??
          '${now.year}/${now.month}/${now.day}';
      _number.text = prefs.getString('report_number') ?? '1';
      _schoolModel =
          (prefs.getInt('report_school_model') ??
                  (prefs.getBool('report_studio_school') == true ? 2 : 1))
              .clamp(1, 3);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final controller in _horizontalScrolls.values) {
      controller.dispose();
    }
    _number.dispose();
    _date.dispose();
    _manager.dispose();
    super.dispose();
  }

  Future<Map<String, Object?>> _load() async {
    final db = DatabaseService.instance;
    final yearId = await db.activeYearId();
    final id = await db.activeVersionId(yearId);
    final versions = await db.rows('timetable_versions');
    return {
      'yearId': yearId,
      'year': (await db.activeYear())?['name'],
      'settings': await db.getSettings(),
      'version':
          versions.where((v) => v['id'] == id).firstOrNull ??
          <String, Object?>{},
      'entries': await db.entriesDetailed(versionId: id),
      'sections': await db.sectionsDetailed(),
      'teachers': await db.rows('teachers', orderBy: 'name'),
      'requirements': await db.requirementsDetailed(),
      'qualifications': await db.rows('teacher_subjects'),
      'teacherGrades': await db.rows('teacher_grades'),
      'teacherSubjectGrades': await db.rows('teacher_subject_grades'),
      'subjectBlockedSlots': await db.rows('subject_blocked_slots'),
      'availability': await db.rows('teacher_availability'),
      'subjects': await db.rows('subjects', orderBy: 'name'),
      'days': await db.rows('school_days', orderBy: 'position'),
      'slots': await db.rows('time_slots', orderBy: 'position'),
    };
  }

  List<Map<String, Object?>> _rows(Map<String, Object?> data, String key) =>
      (data[key] as List).cast<Map<String, Object?>>();
  String _school(Map<String, Object?> data) =>
      '${(data['settings'] as Map)['school_name'] ?? 'مدرستي'}';
  bool get _isStudio => _scope != 'school' || _schoolModel != 1;

  StudioReportDetails _studioDetails(Map<String, Object?> data) {
    final scope = _scope;
    final sectionLayout = scope == 'section' ? _layout(data) : null;
    final section = sectionLayout?.sections.firstOrNull;
    final title = switch (scope) {
      'section' when section != null =>
        'الجدول الأسبوعي — ${sectionLayout!.sectionTitle(section)}',
      'section' => 'الجدول الأسبوعي للصف / الشعبة',
      'teacher' =>
        'الجدول الأسبوعي للمعلم — ${_rows(data, 'teachers').where((t) => t['id'] == _teacherId).firstOrNull?['name'] ?? ''}',
      _ => StudioReportDetails.schoolTitle,
    };
    return StudioReportDetails(
      title: title,
      school: _school(data),
      year: '${data['year'] ?? ''}',
      number: _number.text.trim(),
      date: _date.text.trim(),
      manager: _manager.text.trim(),
    );
  }

  ReferenceTimetableLayout _layout(Map<String, Object?> data) {
    var entries = _rows(data, 'entries');
    var sections = _rows(data, 'sections');
    if (_scope == 'section' && _sectionId != null) {
      sections = sections.where((s) => s['id'] == _sectionId).toList();
      entries = entries.where((e) => e['section_id'] == _sectionId).toList();
    }
    if (_scope == 'teacher' && _teacherId != null) {
      entries = entries.where((e) => e['teacher_id'] == _teacherId).toList();
      final ids = entries.map((e) => e['section_id']).toSet();
      sections = sections.where((s) => ids.contains(s['id'])).toList();
    }
    return ReferenceTimetableLayout(
      entries: entries,
      sections: sections,
      days: _rows(data, 'days'),
      slots: _rows(data, 'slots'),
      templateColumns: !_isStudio && _template,
    );
  }

  LoadReportKind get _loadKind => switch (_kind) {
    'workload' => LoadReportKind.teachers,
    'requirements' => LoadReportKind.requirements,
    _ => LoadReportKind.subjects,
  };

  List<List<String>> _listReport(Map<String, Object?> data) {
    if (_kind == 'subject_load') {
      return subjectLoadRows(
        sections: _rows(data, 'sections'),
        subjects: _rows(data, 'subjects'),
        requirements: _rows(data, 'requirements'),
      );
    }
    if (_kind == 'workload') {
      final load = const TeacherWorkloadService().calculate(
        teachers: _rows(data, 'teachers'),
        entries: _rows(data, 'entries'),
        days: _rows(data, 'days'),
        slots: _rows(data, 'slots'),
      );
      return teacherLoadRows(load);
    }
    return requirementRows(_rows(data, 'requirements'), _rows(data, 'entries'));
  }

  Future<void> _export(
    Map<String, Object?> data,
    String format, {
    bool preview = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final school = _school(data);
      final details = _kind == 'timetable' ? _studioDetails(data) : null;
      final title = details?.title ?? _types[_kind]!;
      final fileTitle = title.replaceAll(RegExp(r'[<>:"/\\|?*]'), '–');
      final number = _number.text.trim(),
          date = _date.text.trim(),
          manager = _manager.text.trim();
      final paper = _paper, orientation = _orientation;
      final loadKind = _loadKind;
      final schoolTimetable = _kind == 'timetable' && _scope == 'school';
      final layout = _kind == 'timetable' ? _layout(data) : null;
      final studio = schoolTimetable && _studioSchool ? details : null;
      final cardReports =
          layout == null || (schoolTimetable && _schoolModel != 3)
          ? const <CardTimetableReport>[]
          : _cardReports(layout, details!, school: schoolTimetable);
      final rows = cardReports.isNotEmpty
          ? cardReports.expand((report) => report.rows).toList()
          : schoolTimetable
          ? layout!.classGroups
                .expand(studio == null ? layout.rows : layout.studioRows)
                .toList()
          : _listReport(data);
      final reportColors = _kind == 'workload'
          ? <int?>[
              ...WorkloadReportPalette.colors(rows.sublist(0, rows.length - 1)),
              null,
            ]
          : const <int?>[];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('report_manager', manager);
      await prefs.setString('report_effective_date', date);
      await prefs.setString('report_number', number);
      final pdf = PdfReportService();
      Uint8List bytes;
      if (format == 'pdf') {
        final page = paper == 'A3' ? PdfPageFormat.a3 : PdfPageFormat.a4;
        final size = orientation == 'portrait' ? page.portrait : page.landscape;
        bytes = cardReports.isNotEmpty
            ? await pdf.buildCardTimetablePdf(
                reports: cardReports,
                pageFormat: size,
              )
            : schoolTimetable
            ? await pdf.buildReferenceTimetablePdf(
                layout: layout!,
                schoolName: school,
                reportNumber: number,
                effectiveDate: date,
                managerName: manager,
                studio: studio,
                pageFormat: size,
              )
            : await const LoadReportPdf().build(
                kind: loadKind,
                schoolName: school,
                rows: rows,
                pageFormat: size,
              );
      } else if (format == 'csv') {
        String quote(String text) => '"${text.replaceAll('"', '""')}"';
        bytes = Uint8List.fromList(
          utf8.encode(
            '\uFEFF${rows.map((r) => r.map(quote).join(',')).join('\r\n')}',
          ),
        );
      } else {
        const office = ReferenceOfficeService();
        bytes = cardReports.isNotEmpty
            ? office.cardTimetable(
                cardReports,
                word: format == 'docx',
                paper: paper,
                orientation: orientation,
              )
            : schoolTimetable
            ? office.timetable(
                layout: layout!,
                schoolName: school,
                word: format == 'docx',
                paper: paper,
                orientation: orientation,
                number: number,
                date: date,
                manager: manager,
                studio: studio,
              )
            : office.list(
                title: title,
                schoolName: school,
                rows: rows,
                rowColors: reportColors,
                word: format == 'docx',
                paper: paper,
                orientation: orientation,
              );
      }
      if (preview) {
        await pdf.preview(bytes);
      } else {
        final path = await FileSaveService().saveBytes(
          dialogTitle: 'حفظ $title',
          fileName:
              '$fileTitle-$paper-${orientation == 'portrait' ? 'عمودي' : 'أفقي'}.$format',
          allowedExtensions: [format],
          bytes: bytes,
        );
        if (path != null && mounted)
          showMessage(context, 'تم حفظ التقرير: $path');
      }
    } catch (e) {
      if (mounted) showMessage(context, 'تعذر إنشاء التقرير: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<CardTimetableReport> _cardReports(
    ReferenceTimetableLayout layout,
    StudioReportDetails heading, {
    required bool school,
  }) {
    final colors = {
      for (final entry
          in InterfaceSettings.instance.studio.subjectColors.entries)
        entry.key: entry.value.toARGB32(),
    };
    return [
      if (school)
        for (var week = 0; week < _schoolWeeks; week++)
          CardTimetableReport.school(
            layout,
            _schoolWeeks == 1 ? heading : heading.forWeek(week),
            subjectColors: colors,
          )
      else
        CardTimetableReport.individual(
          layout,
          heading,
          teacher: _scope == 'teacher',
          subjectColors: colors,
        ),
    ];
  }

  void _selectReport(String report) {
    setState(() {
      _kind = _types.containsKey(report) ? report : 'timetable';
      _scope = _kind == 'timetable' ? report : 'school';
      _paper = report == 'school' ? 'A3' : 'A4';
      _orientation = 'landscape';
      _showFullSchool = false;
      _swapFirst = null;
    });
    if (_kind == 'timetable') {
      _scroll.jumpTo(0);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _exportKey.currentContext;
      if (mounted && target != null && _kind == report) {
        Scrollable.ensureVisible(target);
      }
    });
  }

  Widget _reportChoices(Map<String, Object?> data) {
    final selected = _kind == 'timetable' ? _scope : _kind;
    final scheme = Theme.of(context).colorScheme;
    String count(String key) => studioNumber(_rows(data, key).length);
    final choices = [
      (
        'school',
        'الجدول الكامل',
        '${count('sections')} صفوف · ${count('entries')} حصة',
        Glyphs.calendarRange,
        StudioTone.lavender,
      ),
      (
        'teacher',
        'جداول المعلمين',
        '${count('teachers')} جداول للمعلمين',
        Glyphs.usersRound,
        StudioTone.teal,
      ),
      (
        'section',
        'جداول الصفوف',
        '${count('sections')} جداول للشعب',
        Glyphs.graduationCap,
        StudioTone.blue,
      ),
      (
        'workload',
        'النصاب الأسبوعي',
        'الموزع والمتبقي وفراغات المعلمين',
        Glyphs.chartColumn,
        StudioTone.peach,
      ),
      (
        'requirements',
        'الحصص المطلوبة',
        'المطلوب والموزع والمتبقي',
        Glyphs.clipboardCheck,
        StudioTone.rose,
      ),
      (
        'subject_load',
        'النصاب لكل صف ومادة',
        'الحصص الأسبوعية والمجاميع',
        Icons.table_chart_outlined,
        StudioTone.green,
      ),
    ];
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = bounds.maxWidth >= 1080
            ? 6
            : bounds.maxWidth >= 600
            ? 3
            : 2;
        final width = (bounds.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (id, title, description, icon, tone) in choices)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: selected == id,
                  button: true,
                  child: Material(
                    color: scheme.surface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(21),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    child: InkWell(
                      key: ValueKey('report-kind-$id'),
                      onTap: () => _selectReport(id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            height: 111,
                            color: tone.ink(context).withValues(alpha: .09),
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                Positioned(
                                  top: 19,
                                  left: width * .13,
                                  right: width * .13,
                                  child: Transform.rotate(
                                    angle: -.09,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: scheme.surface,
                                        borderRadius: BorderRadius.circular(11),
                                        boxShadow: [
                                          BoxShadow(
                                            color: tone
                                                .ink(context)
                                                .withValues(alpha: .14),
                                            blurRadius: 14,
                                          ),
                                        ],
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Column(
                                          children: [
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    icon,
                                                    size: 11,
                                                    color: tone.ink(context),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    title,
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: tone.ink(context),
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 7),
                                            for (int r = 0; r < 7; r++)
                                              Row(
                                                children: [
                                                  for (
                                                    int col = 0;
                                                    col < 7;
                                                    col++
                                                  )
                                                    Expanded(
                                                      child: Container(
                                                        margin:
                                                            const EdgeInsets.all(
                                                              .8,
                                                            ),
                                                        height: 8,
                                                        decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                1.5,
                                                              ),
                                                          color: tone
                                                              .ink(context)
                                                              .withValues(
                                                                alpha:
                                                                    .12 +
                                                                    ((r * 3 + col * 2) %
                                                                            5) *
                                                                        .09,
                                                              ),
                                                        ),
                                                      ),
                                                    ),
                                                ],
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
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 15,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  description,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                    height: 1.55,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _schoolLayoutChoice() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          for (final (mode, label) in const [
            (1, 'النموذج الأول'),
            (2, 'النموذج الثاني'),
            (3, 'النموذج الثالث'),
          ])
            Expanded(
              child: Semantics(
                selected: _schoolModel == mode,
                button: true,
                child: Material(
                  color: _schoolModel == mode
                      ? scheme.surface
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: ValueKey('school-report-model-$mode'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      setState(() {
                        _schoolModel = mode;
                        _swapFirst = null;
                      });
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setInt('report_school_model', mode);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 11,
                        horizontal: 4,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _schoolModel == mode
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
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
  }

  void _previewMode(bool full) {
    setState(() {
      _showFullSchool = full;

      _swapFirst = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _paperPreview(
    Map<String, Object?> data,
    ReferenceTimetableLayout layout, {
    bool thumbnail = false,
    List<Map<String, Object?>?>? group,
    Map<String, Object?>? day,
    bool first = true,
    bool last = true,
    ScrollController? horizontal,
  }) {
    if (_schoolModel == 3) {
      return _matrixPreview(
        _cardReports(layout, _studioDetails(data), school: true).first,
        data,
        thumbnail: thumbnail,
      );
    }
    return ReferenceTimetablePreview(
      layout: layout,
      school: _school(data),
      number: _number.text,
      date: _date.text,
      manager: _manager.text,
      studio: _studioSchool ? _studioDetails(data) : null,
      thumbnail: thumbnail,
      group: group,
      day: day,
      showHeader: first,
      showFooter: last,
      horizontalController: horizontal,
      onLessonTap: thumbnail ? null : (entry) => _tapReportLesson(entry, data),
      selectedEntryId: _swapFirst?['id'] as int?,
      validTargetIds: thumbnail
          ? const {}
          : {
              for (final item in _reportSwapReasons(data).entries)
                if (item.value == null) item.key,
            },
    );
  }

  _ReportHorizontalScroll _horizontalScroll(int group) => _horizontalScrolls
      .putIfAbsent((_schoolModel, group), _ReportHorizontalScroll.new);

  List<WidgetBuilder> _schoolReportParts(
    Map<String, Object?> data,
    ReferenceTimetableLayout layout,
  ) {
    if (_schoolModel == 3) {
      final reports = _cardReports(layout, _studioDetails(data), school: true);
      final result = <WidgetBuilder>[];
      for (final (week, report) in reports.indexed) {
        if (week > 0)
          result.add((_) => const Divider(height: 44, thickness: 2));
        final starts = [
          0,
          for (var r = 1; r < report.cells.length; r++)
            if (report.startsDay(r)) r,
          report.cells.length,
        ];
        for (var i = 0; i < starts.length - 1; i++) {
          result.add(
            (_) => _matrixPreview(
              report,
              data,
              rows: (starts[i], starts[i + 1]),
              horizontal: _horizontalScroll(week),
            ),
          );
        }
      }
      return result;
    }
    final days = layout.days.isEmpty ? [null] : layout.days;
    return [
      for (final (groupIndex, group) in layout.classGroups.indexed)
        for (final (dayIndex, day) in days.indexed)
          (_) => _paperPreview(
            data,
            layout,
            group: group,
            day: day,
            first: dayIndex == 0,
            last: dayIndex == days.length - 1,
            horizontal: _horizontalScroll(groupIndex),
          ),
    ];
  }

  Future<void> _editDocument() async {
    final num = TextEditingController(text: _number.text),
        date = TextEditingController(text: _date.text),
        manager = TextEditingController(text: _manager.text);
    final ok = await showEditor<bool>(
      context,
      'بيانات المستند والتوقيع',
      (ctx, _) => formStack([
        editField('رقم الجدول', num),
        editField('تاريخ العمل بالجدول', date),
        editField('مدير المدرسة', manager),
        sheetAction('حفظ', () => Navigator.pop(ctx, true), icon: Icons.check),
      ]),
    );
    if (ok != true || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('report_number', num.text.trim());
      await prefs.setString('report_manager', manager.text.trim());
      await prefs.setString('report_effective_date', date.text.trim());
      if (mounted)
        setState(() {
          _number.text = num.text;
          _date.text = date.text;
          _manager.text = manager.text;
        });
    } catch (e) {
      if (mounted)
        showMessage(context, 'تعذر حفظ بيانات المستند. $e', error: true);
    }
  }

  Future<void> _showQuality(Map<String, Object?> data) async {
    final quality = ScheduleComparisonService.evaluate(
      entries: _rows(data, 'entries'),
      slots: _rows(data, 'slots'),
      days: _rows(data, 'days'),
      requirements: _rows(data, 'requirements'),
    );
    await showEditor<void>(
      context,
      'تحليل جودة الجدول',
      (ctx, _) => formStack([
        for (final item in [
          ('فراغات المعلمين', quality.teacherGaps),
          ('أكثر فراغات لمعلم في يوم', quality.worstTeacherDayGaps),
          ('مؤشر توازن المواد', quality.subjectBalancePenalty),
          ('مؤشر تباعد التكرار', quality.repeatSpacingPenalty),
        ])
          ListTile(title: Text(item.$1), trailing: Text(studioNumber(item.$2))),
        sheetNote(
          ctx,
          'القيمة الأقل أفضل. راجع فحص التعارضات قبل اعتماد الجدول.',
        ),
      ]),
    );
  }

  Future<void> _exportSheet(Map<String, Object?> data) async {
    var format = _format, paper = _paper, orientation = _orientation;
    const sizes = [
      ('A4', 'landscape', 'A4 أفقي'),
      ('A4', 'portrait', 'A4 عمودي'),
      ('A3', 'landscape', 'A3 أفقي'),
    ];
    final action = await showEditor<String>(context, 'الطباعة والتصدير', (
      ctx,
      update,
    ) {
      final scheme = Theme.of(ctx).colorScheme;
      Widget options(
        List<(String, String)> values,
        String selected,
        ValueChanged<String> change,
      ) => DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              for (final (title, id) in values)
                Expanded(
                  child: Semantics(
                    selected: selected == id,
                    child: TextButton(
                      key: ValueKey('report-format-${title.toLowerCase()}'),
                      style: TextButton.styleFrom(
                        backgroundColor: id == selected ? scheme.surface : null,
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        foregroundColor: id == selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => update(() => change(id)),
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      final name = _formats.firstWhere((f) => f.$2 == format).$1;
      return formStack([
        labeled(
          'حجم الورق',
          options(
            [for (final s in sizes) (s.$3, s.$1 + s.$2)],
            paper + orientation,
            (value) {
              final size = sizes.firstWhere((v) => v.$1 + v.$2 == value);
              paper = size.$1;
              orientation = size.$2;
            },
          ),
        ),
        labeled(
          'صيغة الملف',
          options(
            [for (final f in _formats) (f.$1, f.$2)],
            format,
            (value) => format = value,
          ),
        ),
        sheetNote(
          ctx,
          format == 'pdf'
              ? 'عاين المستند قبل الطباعة أو احفظه بصيغة PDF.'
              : format == 'csv'
              ? 'تُحفظ البيانات في جدول نصي دون تنسيق الورق.'
              : 'احفظ التقرير بصيغة $name.',
        ),
        if (format == 'pdf')
          sheetAction(
            'معاينة وطباعة',
            () => Navigator.pop(ctx, 'print'),
            icon: Icons.print_outlined,
          ),
        sheetAction(
          'حفظ $name',
          () => Navigator.pop(ctx, 'save'),
          icon: Icons.download_outlined,
        ),
        if (_kind == 'timetable')
          OutlinedButton.icon(
            onPressed: _editDocument,
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('بيانات المستند والتوقيع'),
          ),
      ]);
    });
    if (!mounted || action == null) return;
    setState(() {
      _paper = paper;
      _orientation = orientation;
      _format = format;
    });
    await _export(data, format, preview: action == 'print');
  }

  Widget _individualPicker(List<Map<String, Object?>> options) {
    final teacher = _scope == 'teacher';
    return StudioCard(
      tone: teacher ? StudioTone.lavender : StudioTone.green,
      child: DropdownButtonFormField<int>(
        key: ValueKey('report-entity-$_scope'),
        initialValue: teacher ? _teacherId : _sectionId,
        decoration: InputDecoration(
          labelText: teacher ? 'اختر المعلم' : 'اختر الصف والشعبة',
        ),
        isExpanded: true,
        items: [
          for (final row in options)
            DropdownMenuItem(
              value: row['id'] as int,
              child: Text(
                teacher
                    ? '${row['name']}'
                    : 'الصف ${displayGradeName(row['grade_name'])} / ${row['section_name']}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: options.isEmpty
            ? null
            : (id) => setState(() {
                if (teacher) {
                  _teacherId = id;
                } else {
                  _sectionId = id;
                }
                _swapFirst = null;
              }),
      ),
    );
  }

  Widget _matrixPreview(
    CardTimetableReport report,
    Map<String, Object?> data, {
    bool thumbnail = false,
    (int, int)? rows,
    ScrollController? horizontal,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final reasons = _reportSwapReasons(data);
    final columnCount = report.cells.first.length;
    final showSymbols = _scope == 'teacher';
    final page = _paper == 'A3' ? PdfPageFormat.a3 : PdfPageFormat.a4;
    final format = _orientation == 'portrait' ? page.portrait : page.landscape;

    Widget cell(ReportCell cell, int row) {
      final lesson = cell.lessons.firstOrNull;
      final selected = cell.lessons.any(
        (entry) =>
            _swapFirst?['id'] != null && _swapFirst?['id'] == entry.entry['id'],
      );
      final valid = cell.lessons.any(
        (entry) =>
            reasons.containsKey(entry.entry['id']) &&
            reasons[entry.entry['id']] == null,
      );
      final base = lesson == null
          ? scheme.surfaceContainerLow
          : Color(lesson.color);
      final highlight = selected ? swapSourceColor : swapTargetColor;
      final color = selected || valid
          ? Color.alphaBlend(highlight.withValues(alpha: .18), base)
          : base;
      final ink = studioInk(color);
      final corners = BorderRadius.circular(report.separatesDays ? 9 : 6);
      return Padding(
        padding: EdgeInsets.all(report.separatesDays ? 2.2 : 1.5),
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: corners,
            side: selected || valid
                ? BorderSide(color: highlight, width: selected ? 3 : 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: corners,
            onTap: thumbnail || lesson == null
                ? null
                : () => _tapReportLesson(lesson.entry, data),
            child: LayoutBuilder(
              builder: (context, bounds) {
                return Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: bounds.maxWidth - 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (lesson == null)
                            Text(
                              cell.label.isEmpty ? '—' : cell.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: ink,
                                fontSize: report.separatesDays ? 10 : 11,
                                fontWeight: row == 0
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          for (final entry in cell.lessons) ...[
                            if (showSymbols)
                              Text(
                                studioSubject(
                                  ReferenceTimetableLayout.number(
                                    entry.entry['subject_id'],
                                  ),
                                  entry.subject,
                                ).$1,
                                style: TextStyle(color: ink, fontSize: 11),
                              ),
                            Text(
                              entry.subject,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: ink,
                                fontSize: report.separatesDays ? 10 : 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              entry.detail,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: ink, fontSize: 9),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    if (report.separatesDays) {
      final nextDay = report.cells.indexed
          .where((pair) => report.startsDay(pair.$1))
          .firstOrNull
          ?.$1;
      final (start, end) =
          rows ??
          (0, thumbnail ? nextDay ?? report.cells.length : report.cells.length);
      return LayoutBuilder(
        key: start == 0 ? const ValueKey('school-card-matrix') : null,
        builder: (context, bounds) {
          const colWidth = 90.0;
          final width = (columnCount * colWidth).clamp(
            bounds.maxWidth,
            double.infinity,
          );
          return ColoredBox(
            color: scheme.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (start == 0) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          Text(
                            report.heading.schoolLine,
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            report.heading.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (report.heading.detailsLine.isNotEmpty)
                            Text(
                              report.heading.detailsLine,
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                SingleChildScrollView(
                  controller: horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        for (
                          var rowIndex = start;
                          rowIndex < end;
                          rowIndex++
                        ) ...[
                          if (report.startsDay(rowIndex))
                            Divider(height: 12, color: scheme.outlineVariant),
                          SizedBox(
                            height: rowIndex == 0 ? 44 : 48,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (columnIndex, entry)
                                    in report.cells[rowIndex].indexed)
                                  Expanded(
                                    key: ValueKey(
                                      'report-matrix-cell-$rowIndex-$columnIndex',
                                    ),
                                    child: cell(entry, rowIndex),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!thumbnail && end == report.cells.length)
                  Text(report.heading.signature, textAlign: TextAlign.end),
              ],
            ),
          );
        },
      );
    }

    final nativeWidth = (columnCount * 90.0).clamp(680.0, double.infinity);
    final nativeHeight = nativeWidth * format.height / format.width;
    final paper = FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: nativeWidth,
        height: nativeHeight,
        child: ColoredBox(
          color: scheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: (CardTimetableReport.headerFraction * 1000).round(),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(report.heading.schoolLine),
                        Text(
                          report.heading.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(report.heading.detailsLine),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex:
                      ((1 -
                                  CardTimetableReport.headerFraction -
                                  CardTimetableReport.footerFraction) *
                              1000)
                          .round(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (rowIndex, row) in report.cells.indexed)
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (columnIndex, entry) in row.indexed)
                                Expanded(
                                  key: ValueKey(
                                    'report-matrix-cell-$rowIndex-$columnIndex',
                                  ),
                                  child: cell(entry, rowIndex),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  flex: (CardTimetableReport.footerFraction * 1000).round(),
                  child: FittedBox(
                    alignment: AlignmentDirectional.centerEnd,
                    fit: BoxFit.scaleDown,
                    child: Text(report.heading.signature),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return AspectRatio(
      key: const ValueKey('report-card-matrix'),
      aspectRatio: format.width / format.height,
      child: thumbnail
          ? paper
          : InteractiveViewer(
              minScale: 1,
              maxScale: 6,
              panEnabled: true,
              child: paper,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<Map<String, Object?>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return emptyState(
            icon: Icons.error_outline,
            title: 'تعذر تحميل التقارير',
            message: '${snapshot.error}',
          );
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!;
        final sections = _rows(data, 'sections'),
            teachers = _rows(data, 'teachers');
        if (!sections.any((s) => s['id'] == _sectionId))
          _sectionId = sections.firstOrNull?['id'] as int?;
        if (!teachers.any((t) => t['id'] == _teacherId))
          _teacherId = teachers.firstOrNull?['id'] as int?;
        final school = _kind == 'timetable' && _scope == 'school';
        final individual = _kind == 'timetable' && !school;
        final ready = _kind == 'workload'
            ? teachers.isNotEmpty
            : _kind == 'requirements'
            ? _rows(data, 'requirements').isNotEmpty
            : _kind == 'subject_load'
            ? sections.isNotEmpty && _rows(data, 'subjects').isNotEmpty
            : !individual ||
                  (_scope == 'teacher'
                      ? _teacherId != null
                      : _sectionId != null);
        final layout = _kind == 'timetable' && ready ? _layout(data) : null;
        final parts = school && _showFullSchool
            ? _schoolReportParts(data, layout!)
            : const <WidgetBuilder>[];
        return Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: AbsorbPointer(
                absorbing: _busy,
                child: ListView.builder(
                  key: const ValueKey('report-library-scroll'),
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  itemCount:
                      parts.length + 1 + (school && _showFullSchool ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (school &&
                        _showFullSchool &&
                        index == parts.length + 1) {
                      return Wrap(
                        spacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _editDocument,
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('بيانات المستند'),
                          ),
                          TextButton.icon(
                            onPressed: _reportUndoAvailable && !_busy
                                ? _undoReportSwap
                                : null,
                            icon: const Icon(Icons.undo),
                            label: const Text('تراجع عن التعديل'),
                          ),
                        ],
                      );
                    }
                    if (index > 0) {
                      return KeyedSubtree(
                        key: ValueKey((_schoolModel, index)),
                        child: parts[index - 1](context),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          school && _showFullSchool
                              ? 'معاينة التقرير'
                              : 'التقارير',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 14),
                        if (!school || !_showFullSchool) ...[
                          pageHeading(
                            'مكتبة التقارير',
                            '',
                            tone: StudioTone.teal,
                            icon: Icons.description_outlined,
                            trailing: IconButton(
                              style: IconButton.styleFrom(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              tooltip: 'تحديث البيانات',
                              icon: const Icon(Icons.refresh),
                              onPressed: () => setState(() {
                                _swapFirst = null;
                                _future = _load();
                              }),
                            ),
                          ),
                          _reportChoices(data),
                          ListTile(
                            title: const Text('تحليل جودة الجدول'),
                            subtitle: const Text(
                              'توزيع المواد وفراغات المعلمين',
                            ),
                            leading: const Icon(Icons.insights_outlined),
                            onTap: () => _showQuality(data),
                          ),
                          ListTile(
                            title: const Text('بيانات المستند والتوقيع'),
                            subtitle: const Text(
                              'اسم المدير ورقم الجدول والتاريخ',
                            ),
                            leading: const Icon(Icons.edit_outlined),
                            onTap: _editDocument,
                          ),
                        ],
                        const SizedBox(height: 12),
                        if (school) ...[
                          StudioCard(
                            tone: StudioTone.gold,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_showFullSchool)
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'الجدول الكامل',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => _previewMode(false),
                                        icon: const Icon(
                                          Icons.library_books_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('المكتبة'),
                                      ),
                                    ],
                                  ),
                                _schoolLayoutChoice(),
                                if (_schoolModel == 1)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    title: const Text(
                                      'القالب المرجعي بـ ١٢ خانة',
                                    ),
                                    value: _template,
                                    onChanged: (v) =>
                                        setState(() => _template = v ?? false),
                                  ),
                                if (_schoolModel == 3)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: DropdownButtonFormField<int>(
                                      key: const ValueKey(
                                        'report-repeat-weeks',
                                      ),
                                      decoration: const InputDecoration(
                                        labelText: 'تكرار الجدول',
                                      ),
                                      initialValue: _schoolWeeks,
                                      items: [
                                        for (final (index, label) in const [
                                          'أسبوع واحد',
                                          'أسبوعان',
                                          '٣ أسابيع',
                                          '٤ أسابيع',
                                        ].indexed)
                                          DropdownMenuItem(
                                            value: index + 1,
                                            child: Text(label),
                                          ),
                                      ],
                                      onChanged: (weeks) {
                                        if (weeks != null)
                                          setState(() {
                                            _schoolWeeks = weeks;
                                            _swapFirst = null;
                                          });
                                      },
                                    ),
                                  ),
                                if (_schoolModel == 3 && _schoolWeeks > 1)
                                  const Text(
                                    'يتكرّر الجدول نفسه في صفحة مستقلة لكل أسبوع بدءًا من التاريخ المحدد.',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                const SizedBox(height: 8),
                                if (!_showFullSchool) ...[
                                  KeyedSubtree(
                                    key: const ValueKey(
                                      'school-report-large-preview',
                                    ),
                                    child: _paperPreview(
                                      data,
                                      layout!,
                                      thumbnail: true,
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => _previewMode(true),
                                    icon: const Icon(
                                      Icons.open_in_full_outlined,
                                    ),
                                    label: const Text('فتح الجدول الكامل'),
                                  ),
                                ] else
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 5,
                                    children: [
                                      FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 42),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        key: const ValueKey(
                                          'school-export-toggle',
                                        ),
                                        onPressed: () => _exportSheet(data),
                                        icon: const Icon(
                                          Icons.print_outlined,
                                          size: 17,
                                        ),
                                        label: const Text(
                                          'الطباعة والتصدير',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 42),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () => _previewMode(false),
                                        icon: const Icon(
                                          Icons.close_fullscreen_outlined,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'العودة إلى المعاينة',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (individual) ...[
                          _individualPicker(
                            _scope == 'teacher' ? teachers : sections,
                          ),
                          const SizedBox(height: 12),
                        ],

                        if (_kind != 'timetable') SizedBox(key: _exportKey),
                        if (!school || !_showFullSchool)
                          FilledButton.icon(
                            key: const ValueKey('report-open-export'),
                            onPressed: ready ? () => _exportSheet(data) : null,
                            icon: const Icon(Icons.print_outlined),
                            label: const Text('الطباعة والتصدير'),
                          ),
                        const SizedBox(height: 12),
                        if (school && _showFullSchool) ...[
                          if (_swapFirst != null || _reportUndoAvailable)
                            _reportSwapControls()
                          else
                            const Text(
                              'مرّر أفقيًا لرؤية بقية الصفوف. اضغط حصتين من الشعبة نفسها للتبديل.',
                              style: TextStyle(fontSize: 12),
                            ),
                        ] else if (individual && ready) ...[
                          _reportSwapControls(),
                          _matrixPreview(
                            _cardReports(
                              layout!,
                              _studioDetails(data),
                              school: false,
                            ).single,
                            data,
                          ),
                        ] else if (!school && !individual)
                          StudioCard(
                            tone: StudioTone.teal,
                            padding: EdgeInsets.zero,
                            child: LoadReportPreview(
                              rows: _listReport(data),
                              kind: _loadKind,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Keeps the columns aligned when the vertical list mounts one day at a time.
class _ReportHorizontalScroll extends ScrollController {
  _ReportHorizontalScroll() : super(keepScrollOffset: false);

  final _listeners = <ScrollPosition, VoidCallback>{};
  double _offset = 0;
  bool _synchronizing = false;

  @override
  double get initialScrollOffset => _offset;

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    void alignOthers() {
      if (_synchronizing || !position.hasContentDimensions) return;
      _offset = position.pixels.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      _synchronizing = true;
      try {
        for (final other in positions) {
          if (identical(other, position) || !other.hasContentDimensions)
            continue;
          final offset = _offset.clamp(
            other.minScrollExtent,
            other.maxScrollExtent,
          );
          if (other.pixels != offset) other.jumpTo(offset);
        }
      } finally {
        _synchronizing = false;
      }
    }

    _listeners[position] = alignOthers;
    position.addListener(alignOthers);
  }

  @override
  void detach(ScrollPosition position) {
    position.removeListener(_listeners.remove(position)!);
    super.detach(position);
  }
}

class ReferenceTimetablePreview extends StatelessWidget {
  const ReferenceTimetablePreview({
    required this.layout,
    required this.school,
    required this.number,
    required this.date,
    required this.manager,
    this.onLessonTap,
    this.selectedEntryId,
    this.validTargetIds = const {},
    this.highlightTeacherLessons = false,
    this.studio,
    this.thumbnail = false,
    this.group,
    this.day,
    this.showHeader = true,
    this.showFooter = true,
    this.horizontalController,
    super.key,
  });
  final ReferenceTimetableLayout layout;
  final String school, number, date, manager;
  final ValueChanged<Map<String, Object?>>? onLessonTap;
  final int? selectedEntryId;
  final Set<Object?> validTargetIds;
  final bool highlightTeacherLessons;
  final StudioReportDetails? studio;
  final bool thumbnail;
  final List<Map<String, Object?>?>? group;
  final Map<String, Object?>? day;
  final bool showHeader, showFooter;
  final ScrollController? horizontalController;

  Iterable<List<Map<String, Object?>?>> get _groups {
    if (group case final single?) return [single];
    final groups = layout.classGroups;
    return thumbnail ? groups.take(1) : groups;
  }

  Iterable<Map<String, Object?>> get _days {
    if (day case final single?) return [single];
    return thumbnail ? layout.days.take(1) : layout.days;
  }

  Widget _interactiveLesson(
    Map<String, Object?>? section,
    Map<String, Object?> day,
    Map<String, Object?> slot,
    Widget child,
  ) {
    final entries = layout.entriesAt(section, day, slot);
    if (entries.length != 1 || onLessonTap == null) return child;
    final entry = entries.single;
    final selected = selectedEntryId != null && entry['id'] == selectedEntryId;
    final target = validTargetIds.contains(entry['id']);
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${entry['subject_name']}، ${entry['teacher_name']}، ${layout.sectionTitle(section!)}، ${day['name']}، الحصة ${layout.lessonNumber(slot)}',
      child: GestureDetector(
        key: ValueKey(
          'report-lesson-${entry['section_id']}-${entry['day_id']}-${entry['slot_id']}',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: () => onLessonTap!(entry),
        child: Container(
          foregroundDecoration: selected || target
              ? BoxDecoration(
                  border: Border.all(
                    color: selected ? swapSourceColor : swapTargetColor,
                    width: selected ? 3 : 2,
                  ),
                )
              : highlightTeacherLessons
              ? BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(
                      color: Color(
                        TimetablePalette.accent(
                          ReferenceTimetableLayout.number(
                            entry['subject_id'],
                            1,
                          ),
                        ),
                      ),
                      width: 3,
                    ),
                  ),
                )
              : null,
          child: child,
        ),
      ),
    );
  }

  Widget _cell(
    String text,
    double width,
    double height, {
    bool shade = false,
    Color? fill,
    bool rotate = false,
  }) => Container(
    width: width,
    height: height,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: fill ?? (shade ? const Color(0xFFE6E6E6) : Colors.white),
      border: Border.all(color: Colors.black54, width: .5),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: rotate
        ? RotatedBox(
            quarterTurns: 3,
            child: Text(
              text,
              style: TextStyle(color: Colors.black, fontSize: 12),
            ),
          )
        : Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black, fontSize: 11),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
  );
  Widget _studioPaper(
    BuildContext context,
    StudioReportDetails details,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final group in _groups)
        Padding(
          padding: EdgeInsets.only(bottom: showFooter ? 12 : 0),
          child: Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(
              12,
              showHeader ? 12 : 0,
              12,
              showFooter ? 12 : 0,
            ),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: const Color(0xff171717), fontSize: 12),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Column(
                  children: [
                    if (showHeader) ...[
                      const Text(
                        StudioReportDetails.ministry,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          details.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(details.schoolLine, textAlign: TextAlign.center),
                      if (details.detailsLine.isNotEmpty)
                        Text(details.detailsLine, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                    ],
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const dayWidth = 62.0;
                        const periodWidth = 83.0;
                        const rowHeight = 43.0;
                        final classWidth =
                            ((constraints.maxWidth - dayWidth - periodWidth) /
                                    group.length)
                                .clamp(93.0, 180.0)
                                .toDouble();
                        Widget box(
                          double width,
                          double height,
                          List<String> lines,
                          Color color, {
                          bool strongTop = false,
                          bool stacked = false,
                        }) => Container(
                          width: width,
                          height: height,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            border: Border(
                              top: BorderSide(
                                color: const Color(0xff333333),
                                width: strongTop ? 1.8 : .5,
                              ),
                              bottom: const BorderSide(
                                color: Color(0xff555555),
                                width: .5,
                              ),
                              left: const BorderSide(
                                color: Color(0xff555555),
                                width: .5,
                              ),
                              right: const BorderSide(
                                color: Color(0xff555555),
                                width: .5,
                              ),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final (i, line) in lines.indexed)
                                  Text(
                                    line,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: stacked && i.isOdd ? 9 : 11,
                                      fontWeight: i.isEven
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );

                        final header = layout.studioHeader(group);
                        const headerColor = Color(0xffe8e9eb);
                        return SingleChildScrollView(
                          key: showHeader
                              ? const ValueKey('studio-report-scroll')
                              : null,
                          controller: horizontalController,
                          scrollDirection: Axis.horizontal,
                          child: Column(
                            children: [
                              if (showHeader)
                                Row(
                                  children: [
                                    for (final (i, label) in header.indexed)
                                      box(
                                        i == 0
                                            ? dayWidth
                                            : i == 1
                                            ? periodWidth
                                            : classWidth,
                                        34,
                                        [label],
                                        headerColor,
                                      ),
                                  ],
                                ),
                              for (final day in _days)
                                Builder(
                                  builder: (context) {
                                    final periods = layout.periodsForDay(
                                      day,
                                      group,
                                    );
                                    final visible = periods;
                                    if (visible.isEmpty)
                                      return const SizedBox.shrink();
                                    final color = Color(layout.dayColor(day));
                                    return Row(
                                      children: [
                                        box(
                                          dayWidth,
                                          rowHeight * visible.length,
                                          ['${day['name'] ?? ''}'],
                                          color,
                                          strongTop: true,
                                        ),
                                        Column(
                                          children: [
                                            for (final (i, slot)
                                                in visible.indexed)
                                              box(
                                                periodWidth,
                                                rowHeight,
                                                [
                                                  ReferenceTimetableLayout.arabic(
                                                    layout.lessonNumber(slot),
                                                  ),
                                                  if (layout
                                                      .studioTime(slot)
                                                      .isNotEmpty)
                                                    layout.studioTime(slot),
                                                ],
                                                color,
                                                strongTop: i == 0,
                                                stacked: true,
                                              ),
                                          ],
                                        ),
                                        for (final section in group)
                                          Column(
                                            children: [
                                              for (final (i, slot)
                                                  in visible.indexed)
                                                _interactiveLesson(
                                                  section,
                                                  day,
                                                  slot,
                                                  box(
                                                    classWidth,
                                                    rowHeight,
                                                    layout.studioLesson(
                                                      section,
                                                      day,
                                                      slot,
                                                    ),
                                                    color,
                                                    strongTop: i == 0,
                                                    stacked: true,
                                                  ),
                                                ),
                                            ],
                                          ),
                                      ],
                                    );
                                  },
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (!thumbnail && showFooter) ...[
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          const Flexible(
                            child: Text(
                              'إعداد الجدول',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              details.signature,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) =>
      studio == null ? _legacyPaper(context) : _studioPaper(context, studio!);

  Widget _legacyPaper(BuildContext context) => Column(
    children: [
      for (final group in _groups)
        Padding(
          padding: EdgeInsets.only(bottom: showFooter ? 16 : 0),
          child: SingleChildScrollView(
            controller: horizontalController,
            scrollDirection: Axis.horizontal,
            child: Container(
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(
                14,
                showHeader ? 14 : 0,
                14,
                showFooter ? 14 : 0,
              ),
              child: Column(
                children: [
                  if (showHeader) ...[
                    SizedBox(
                      width:
                          (MediaQuery.sizeOf(context).width < 600
                              ? 106.0
                              : 96.0) +
                          group.length * 152 +
                          (group.length - 1) * 12,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'إدارة مدرسة: $school',
                              style: TextStyle(color: Colors.black),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'جدول الدروس الاسبوعي رقم ($number)',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.black),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'يعمل بموجبه اعتباراً من تاريخ $date',
                              textAlign: TextAlign.end,
                              style: TextStyle(color: Colors.black),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        _cell('الأيام', 60, 64),
                        _cell(
                          'الدرس',
                          MediaQuery.sizeOf(context).width < 600 ? 46 : 36,
                          64,
                          shade: true,
                        ),
                        for (var gi = 0; gi < group.length; gi++) ...[
                          if (gi > 0) SizedBox(width: 12),
                          Column(
                            children: [
                              _cell(
                                group[gi] == null
                                    ? ''
                                    : layout.sectionTitle(group[gi]!),
                                152,
                                32,
                              ),
                              Row(
                                children: [
                                  _cell('المادة', 76, 32, shade: true),
                                  _cell('المعلم', 76, 32, shade: true),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ],
                  for (final day in _days) ...[
                    if (day != layout.days.first) SizedBox(height: 12),
                    Row(
                      children: [
                        _cell(
                          '${day['name']}',
                          60,
                          layout.periodsForDay(day, group).length * 36.0,
                          rotate: true,
                          fill: Color(layout.dayColor(day)),
                        ),
                        Column(
                          children: [
                            for (final slot in layout.periodsForDay(day, group))
                              _cell(
                                ReferenceTimetableLayout.arabic(
                                  layout.lessonNumber(slot),
                                ),
                                MediaQuery.sizeOf(context).width < 600
                                    ? 46
                                    : 36,
                                36,
                                fill: Color(layout.dayColor(day)),
                              ),
                          ],
                        ),
                        for (var gi = 0; gi < group.length; gi++) ...[
                          if (gi > 0) SizedBox(width: 12),
                          Column(
                            children: [
                              for (final slot in layout.periodsForDay(
                                day,
                                group,
                              ))
                                _interactiveLesson(
                                  group[gi],
                                  day,
                                  slot,
                                  Row(
                                    children: [
                                      _cell(
                                        layout.cellText(
                                          group[gi],
                                          day,
                                          slot,
                                          teacher: false,
                                        ),
                                        76,
                                        36,
                                        fill: Color(layout.dayColor(day)),
                                      ),
                                      _cell(
                                        layout.cellText(
                                          group[gi],
                                          day,
                                          slot,
                                          teacher: true,
                                        ),
                                        76,
                                        36,
                                        fill: Color(layout.dayColor(day)),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (showFooter) ...[
                    SizedBox(height: 12),
                    Text(
                      'مدير المدرسة: $manager',
                      style: TextStyle(color: Colors.black),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
