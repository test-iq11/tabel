import '../../core/editor_sheet.dart';

import 'package:flutter/material.dart';

import '../../core/glyphs.dart';
import '../../core/studio_cards.dart';
import '../../core/timetable_ordering.dart';
import '../../core/studio_widgets.dart';
import '../../core/interface_settings.dart';
import '../../core/smart_widgets.dart';
import '../../core/html_dashboard_hero.dart';
import '../../core/ui_helpers.dart';
import '../../core/jadwali_visuals.dart';
import '../../data/database_service.dart';
import '../../services/schedule_comparison_service.dart';
import '../../services/school_timetable_policy.dart';
import '../smart/smart_access_dialog.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    required this.onNavigate,
    this.onOpenSection,
    this.onOpenTeacher,
    this.onOpenFullReport,
    this.onSubjectSaved,
    this.scrollHeader,
    this.now,
    super.key,
  });
  final ValueChanged<int> onNavigate;
  final ValueChanged<int>? onOpenSection, onOpenTeacher;
  final VoidCallback? onOpenFullReport, onSubjectSaved;
  final Widget? scrollHeader;
  final DateTime Function()? now;
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late Future<Map<String, Object?>> _future;
  DateTime? _selectedDay;
  final _todayKey = GlobalKey();
  static const _dayTitles = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];
  static const _dayNames = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];
  DateTime get _date => _selectedDay ?? widget.now?.call() ?? DateTime.now();
  int _weekday(Object? name) {
    final norm = normalizeSmartText('$name');
    return 1 +
        _dayTitles.indexWhere(
          (day) =>
              normalizeSmartText(day) == norm ||
              _dayNames[_dayTitles.indexOf(day)] == norm,
        );
  }

  DateTime _dateOf(int weekday) {
    final d = _date;
    return DateTime(d.year, d.month, d.day - (d.weekday % 7) + (weekday % 7));
  }

  void _selectDay(DateTime day) {
    setState(() => _selectedDay = day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_todayKey.currentContext case final ctx?)
        Scrollable.ensureVisible(
          ctx,
          alignment: .12,
          duration: InterfaceSettings.instance.design.motion
              ? const Duration(milliseconds: 230)
              : Duration.zero,
        );
    });
  }

  final _sectionByGrade = <int, int>{};
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _load();
  }

  Future<Map<String, Object?>> _load() async {
    final db = DatabaseService.instance;
    final year = await db.activeYearId();
    final version = await db.activeVersionId(year);
    return {
      ...await db.summary(),
      'days': await db.rows('school_days', orderBy: 'position'),
      'slots': await db.rows('time_slots', orderBy: 'position'),
      'requirements': await db.rows('section_subject_requirements'),
      'school': (await db.getSettings())['school_name'],
      'year': (await db.activeYear())?['name'],
      'sections': await db.sectionsDetailed(),
      'entries': version == null
          ? <Map<String, Object?>>[]
          : await db.entriesDetailed(versionId: version),
    };
  }

  Future<void> _search() => showSmartAccess(
    context,
    onNavigate: widget.onNavigate,
    onTeacher: widget.onOpenTeacher,
    onSection: widget.onOpenSection,
    onSubjectSaved: widget.onSubjectSaved,
  );

  Widget _todaySchedule(
    Map<String, Object?> data,
    List<Map<String, Object?>> entries,
    List<Map<String, Object?>> activeDays,
  ) {
    final current = widget.now?.call() ?? DateTime.now();
    final now = _selectedDay ?? current;
    const months = [
      'كانون الثاني',
      'شباط',
      'آذار',
      'نيسان',
      'أيار',
      'حزيران',
      'تموز',
      'آب',
      'أيلول',
      'تشرين الأول',
      'تشرين الثاني',
      'كانون الأول',
    ];
    final arabic = _dayTitles[now.weekday - 1];
    final today = activeDays
        .where((d) => _weekday(d['name']) == now.weekday)
        .firstOrNull;
    Future<void> pickDay() async {
      final date = await showEditor<DateTime>(
        context,
        'اختيار اليوم',
        (ctx, _) => formStack([
          for (final w in [7, 1, 2, 3, 4, 5, 6])
            Builder(
              builder: (c) {
                final d = _dateOf(w);
                final row = activeDays
                    .where((e) => _weekday(e['name']) == w)
                    .firstOrNull;
                return ListTile(
                  key: ValueKey('pick-weekday-$w'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    w == now.weekday
                        ? Icons.check_circle_outline
                        : Icons.calendar_today_outlined,
                    size: 20,
                  ),
                  selected: w == now.weekday,
                  title: Text(
                    '${_dayTitles[w - 1]}، ${studioNumber(d.day)} ${months[d.month - 1]}',
                    style: const TextStyle(fontSize: 14),
                  ),
                  subtitle: Text(
                    row == null
                        ? 'عطلة'
                        : '${studioNumber(entries.where((e) => e['day_id'] == row['id']).length)} حصة',
                  ),
                  trailing: DateUtils.isSameDay(d, current)
                      ? const Text('اليوم')
                      : const Icon(Icons.chevron_left),
                  onTap: () => Navigator.pop(ctx, d),
                );
              },
            ),
          TextButton.icon(
            onPressed: () async {
              final chosen = await showDatePicker(
                context: ctx,
                initialDate: now,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
                currentDate: current,
              );
              if (chosen != null && ctx.mounted) Navigator.pop(ctx, chosen);
            },
            icon: const Icon(Icons.calendar_month),
            label: const Text('اختيار تاريخ آخر'),
          ),
        ], gap: 1),
      );
      if (date != null && mounted) _selectDay(date);
    }

    final sections = (data['sections'] as List).cast<Map<String, Object?>>();
    final sectionsByGrade = <int, List<Map<String, Object?>>>{};
    for (final section in sections) {
      sectionsByGrade
          .putIfAbsent(section['grade_id'] as int, () => [])
          .add(section);
    }
    final columns = [
      for (final group in sectionsByGrade.entries)
        group.value.firstWhere(
          (section) => section['id'] == _sectionByGrade[group.key],
          orElse: () => group.value.first,
        ),
    ];
    final slots =
        (data['slots'] as List)
            .cast<Map<String, Object?>>()
            .where(
              (slot) => slot['kind'] == 'lesson' && slot['is_available'] != 0,
            )
            .toList()
          ..sort(TimetableOrdering.compare);
    final cells = {
      for (final entry in entries)
        if (today != null && entry['day_id'] == today['id'])
          (entry['section_id'], entry['slot_id']): entry,
    };
    final rowCount = today == null
        ? 0
        : columns.fold<int>(0, (highest, section) {
            final limit = SchoolTimetablePolicy.periodLimit(
              section: section,
              day: today,
              activeDays: activeDays,
              lessonSlots: slots,
              weeklyDemand: (section['required_lessons'] as num?)?.toInt() ?? 0,
            );
            return limit > highest ? limit : highest;
          });
    final scheme = Theme.of(context).colorScheme;
    void openSection(int sectionId) {
      if (widget.onOpenSection case final open?) {
        open(sectionId);
      } else {
        widget.onNavigate(1);
      }
    }

    Widget columnHeading(Map<String, Object?> section) {
      final sectionId = section['id'] as int;
      final gradeId = section['grade_id'] as int;
      final gradeSections = sectionsByGrade[gradeId]!;
      final gradeName = displayGradeName(section['grade_name']);
      return Column(
        children: [
          InkWell(
            key: ValueKey('home-today-section-$sectionId'),
            onTap: () => openSection(sectionId),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              child: Center(
                child: Text(
                  gradeName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ),
          if (gradeSections.length > 1)
            PopupMenuButton<int>(
              key: ValueKey('home-today-choose-section-$gradeId'),
              tooltip: 'اختيار شعبة الصف $gradeName',
              initialValue: sectionId,
              onSelected: (id) => setState(() => _sectionByGrade[gradeId] = id),
              itemBuilder: (_) => [
                for (final option in gradeSections)
                  PopupMenuItem(
                    value: option['id'] as int,
                    child: Text('الشعبة ${option['section_name']}'),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  '${section['section_name']} ▾',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    Widget lessonCell(int sectionId, Object? slotId) {
      final lesson = cells[(sectionId, slotId)];
      if (lesson == null) {
        return Material(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            onTap: () => openSection(sectionId),
            child: Center(
              child: Text(
                '–',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
              ),
            ),
          ),
        );
      }
      final subject = lesson['subject_id'] as int;
      final name = '${lesson['subject_name'] ?? ''}';
      final (tint, ink, _) = lessonPalette(scheme, subject, name);
      final radius = BorderRadius.circular(9);
      return Material(
        color: tint,
        borderRadius: radius,
        child: InkWell(
          key: ValueKey('home-today-lesson-$sectionId-$slotId'),
          borderRadius: radius,
          onTap: () => openSection(sectionId),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 1.5,
                vertical: 1.5,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MediaQuery.sizeOf(context).width > 900
                      ? name
                      : name.replaceFirst(' ', '\n'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w500,
                    fontSize: MediaQuery.sizeOf(context).width > 900 ? 14 : 11,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget matrix() => LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final wide = constraints.maxWidth > 515;
        final gutter = scaler.scale(wide ? 44 : 23);
        final minWidth = gutter + columns.length * scaler.scale(47);
        final width = constraints.maxWidth < minWidth
            ? minWidth
            : constraints.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Column(
              key: const ValueKey('home-today-matrix'),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: gutter,
                      child: const Center(
                        child: Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('#', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                    for (final section in columns)
                      Expanded(child: columnHeading(section)),
                  ],
                ),
                for (var period = 0; period < rowCount; period++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: gutter,
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    studioNumber(period + 1),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (wide)
                                    Text(
                                      studioNumber(
                                        slots[period]['start_time'] ?? '',
                                      ),
                                      style: const TextStyle(fontSize: 9),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          for (final section in columns)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: wide ? 60 : 44,
                                  ),
                                  child: lessonCell(
                                    section['id'] as int,
                                    slots[period]['id'],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    return StudioCard(
      key: _todayKey,
      tone: StudioTone.blue,
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      child: Column(
        key: const ValueKey('home-today-schedule'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  DateUtils.isSameDay(now, current)
                      ? 'جدول اليوم'
                      : 'جدول $arabic',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  key: const ValueKey('home-date-picker'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  onPressed: pickDay,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(
                          '${today?['name'] ?? arabic} ${studioNumber(now.day)} ${months[now.month - 1]}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        const Icon(Glyphs.chevronDown, size: 13),
                      ],
                    ),
                  ),
                ),
              ),
              Flexible(
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed:
                      widget.onOpenFullReport ?? () => widget.onNavigate(10),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'الجدول الكامل',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(Glyphs.arrowLeft, size: 14),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (columns.isNotEmpty) matrix(),
          if (today == null && sections.isNotEmpty) ...[
            const SizedBox(height: 20),
            Icon(Icons.event_busy_outlined, size: 32, color: scheme.primary),
            const SizedBox(height: 10),
            const Text(
              'لا يوجد دوام اليوم',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'اضغط اسم الصف لفتح جدوله الأسبوعي أو اختر يوم دوام.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
            if (activeDays.isNotEmpty && _weekday(activeDays.first['name']) > 0)
              Center(
                child: FilledButton.tonalIcon(
                  onPressed: () =>
                      _selectDay(_dateOf(_weekday(activeDays.first['name']))),
                  icon: const Icon(Icons.today_outlined),
                  label: Text("عرض ${activeDays.first['name']}"),
                ),
              ),
          ],
          if (sections.isEmpty || (entries.isEmpty && today != null))
            OutlinedButton.icon(
              onPressed: () => widget.onNavigate(sections.isEmpty ? 13 : 7),
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                sections.isEmpty
                    ? 'إعداد الصفوف والشعب'
                    : 'لا توجد حصص موزعة · إنشاء الجدول',
              ),
            ),
        ],
      ),
    );
  }

  /// Explain measurable timetable quality without inventing a percentage.
  /// A valid timetable still needs a separate conflict scan before approval.
  Widget _qualityInsights(
    Map<String, Object?> data,
    List<Map<String, Object?>> entries,
  ) {
    final scheme = Theme.of(context).colorScheme;
    List<Map<String, Object?>> source(String key) =>
        (data[key] as List? ?? const [])
            .map((value) => Map<String, Object?>.from(value as Map))
            .toList();
    int value(String k) => (data[k] as num?)?.toInt() ?? 0;
    final pins = entries.where((e) => e['is_locked'] == 1).length;
    final quality = ScheduleComparisonService.evaluate(
      entries: entries,
      slots: source('slots'),
      days: source('days'),
      requirements: source('requirements'),
    );
    final metrics = <(String, String)>[
      ('فراغات المعلمين', '${quality.teacherGaps}'),
      ('أكثر فراغات لمعلم في يوم', '${quality.worstTeacherDayGaps}'),
      ('مؤشر توازن المواد', '${quality.subjectBalancePenalty}'),
      ('مؤشر تباعد التكرار', '${quality.repeatSpacingPenalty}'),
    ];
    return StudioCard(
      tone: StudioTone.lavender,
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: const ValueKey('schedule-quality-insights'),
        leading: const StudioIcon(
          Glyphs.chartNoAxesCombined,
          tone: StudioTone.lavender,
        ),
        title: const Text(
          'تحليل جودة الجدول',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          'فراغات المعلمين وتوازن توزيع المواد',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          for (final metric in metrics)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text(metric.$1)),
                  Text(
                    metric.$2,
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 7),
          Text(
            'القيمة الأقل أفضل في هذه المقاييس. لا تثبت سلامة القيود؛ افحص التعارضات قبل اعتماد الجدول.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => widget.onNavigate(7),
              icon: const Icon(Icons.auto_fix_high_outlined),
              label: const Text('فتح التوزيع والتحسين'),
            ),
          ),
          const SizedBox(height: 14),
          SmartHeading(
            'نبض الجدول',
            action: TextButton.icon(
              onPressed: () => widget.onNavigate(6),
              icon: const Icon(Icons.auto_fix_high_outlined, size: 17),
              label: const Text('فتح فحص التعارضات'),
            ),
          ),
          Container(
            decoration: JadwaliVisuals.panel(context),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _pulseLine(
                  Icons.calendar_month_outlined,
                  'حصص موزعة',
                  '${entries.length} من ${value('الحصص المطلوبة')}',
                  const Color(0xff525fe8),
                ),
                const Divider(height: 18),
                _pulseLine(
                  Icons.lock_outline,
                  'حصص مثبتة بقفل',
                  '$pins حصة لا يغيّرها الإصلاح دون موافقتك',
                  const Color(0xff13a78c),
                ),
                const Divider(height: 18),
                _pulseLine(
                  Icons.info_outline,
                  'فحص التعارضات',
                  'افتح الفحص لمعرفة المشكلات الفعلية، لا تعتمد على نسبة الاكتمال',
                  const Color(0xffe89c36),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SizedBox(height: 20),
          TextButton.icon(
            onPressed: () => widget.onNavigate(13),
            icon: const Icon(Icons.school_outlined),
            label: const Text('إدارة بيانات المدرسة'),
          ),
        ],
      ),
    );
  }

  /// Compact HTML-style daily activity bars, calculated from live placements.
  Widget _dayDistribution(
    List<Map<String, Object?>> entries,
    List<Map<String, Object?>> days,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final counts = [
      for (final day in days)
        entries.where((entry) => entry['day_id'] == day['id']).length,
    ];
    final highest = counts.fold<int>(1, (a, b) => a > b ? a : b);
    final animate =
        !MediaQuery.disableAnimationsOf(context) &&
        InterfaceSettings.instance.design.motion;
    return Container(
      key: const ValueKey('daily-lesson-chart'),
      padding: const EdgeInsets.all(18),
      decoration: JadwaliVisuals.panel(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'توزيع الحصص',
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${studioNumber(counts.fold<int>(0, (a, b) => a + b))} حصة',
                style: TextStyle(fontSize: 12, color: scheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'عدد الحصص في أيام الأسبوع',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 15),
          if (days.isEmpty)
            const Text('أضف أيام الدوام لرؤية التوزيع')
          else
            SizedBox(
              height: 143,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < days.length; i++)
                    Expanded(
                      child: InkWell(
                        key: ValueKey("chart-day-${days[i]['id']}"),
                        onTap: () =>
                            _selectDay(_dateOf(_weekday(days[i]['name']))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                studioNumber(counts[i]),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 5),
                              AnimatedContainer(
                                duration: animate
                                    ? const Duration(milliseconds: 300)
                                    : Duration.zero,
                                curve: Curves.easeOutCubic,
                                height: counts[i] == 0
                                    ? 3.0
                                    : 12.0 + 74.0 * counts[i] / highest,
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(
                                    alpha:
                                        _weekday(days[i]["name"]) ==
                                            _date.weekday
                                        ? .95
                                        : .24,
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(9),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${days[i]['name']}'.replaceFirst(
                                  RegExp(r'^ال'),
                                  '',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _pulseLine(IconData icon, String label, String detail, Color tint) {
    final c = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 39,
          height: 39,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: tint, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              Text(
                detail,
                style: TextStyle(color: c.onSurfaceVariant, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<Map<String, Object?>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError)
          return emptyState(
            icon: Icons.error_outline,
            title: 'تعذر تحميل الملخص',
            message: '${snap.error}',
          );
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());
        final data = snap.data!;
        int value(String key) => (data[key] as num?)?.toInt() ?? 0;
        final entries = (data['entries'] as List).cast<Map<String, Object?>>();
        final days = (data['days'] as List)
            .cast<Map<String, Object?>>()
            .where((d) => d['is_active'] != 0)
            .toList();

        final desktop =
            MediaQuery.sizeOf(context).width > 900 &&
            InterfaceSettings.instance.desktopRail;
        final secondary = <Widget>[
          StudioCard(
            tone: StudioTone.lavender,
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(
                      Glyphs.layoutGrid,
                      color: Theme.of(context).colorScheme.primary,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'وصول سريع',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('smart-search-entry'),
                      tooltip: 'وصول ذكي',
                      onPressed: _search,
                      icon: const Icon(Glyphs.search, size: 18),
                    ),
                    IconButton(
                      tooltip: 'تخصيص الرئيسية',
                      onPressed: () => customizeHome(context),
                      icon: const Icon(Glyphs.slidersHorizontal, size: 18),
                    ),
                  ],
                ),
                for (final (index, id)
                    in InterfaceSettings.instance.shortcuts.indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  ListTile(
                    key: ValueKey('home-shortcut-$id'),
                    contentPadding: EdgeInsets.zero,
                    leading: StudioIcon(
                      shortcutInfo[id]!.$3,
                      tone: const [
                        StudioTone.lavender,
                        StudioTone.teal,
                        StudioTone.peach,
                        StudioTone.blue,
                      ][index % 4],
                    ),
                    title: Text(
                      shortcutInfo[id]!.$1,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: const Icon(Glyphs.chevronLeft, size: 16),
                    onTap: () => widget.onNavigate(id),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          _dayDistribution(entries, days),
        ];
        return RefreshIndicator(
          onRefresh: () async {
            setState(_reload);
            await _future;
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: ListView(
                key: const ValueKey('smart-dashboard-scroll'),
                padding: EdgeInsets.fromLTRB(
                  0,
                  widget.scrollHeader == null ? 16 : 0,
                  0,
                  30,
                ),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.scrollHeader == null ? 16 : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        HtmlDashboardHero(
                          header: widget.scrollHeader,
                          school: data['school'] as String?,
                          onNavigate: widget.onNavigate,
                          joinHeader: widget.scrollHeader != null,
                          year: data['year'] as String?,
                          statistics: [
                            ('صفوف دراسية', value('عدد الصفوف')),
                            ('معلّماً', value('عدد المعلمين')),
                            ('حصة موزعة', entries.length),
                          ],
                          onRepair: () => widget.onNavigate(6),
                          onTimetable: () => widget.onNavigate(1),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 22),
                        if (desktop)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 66,
                                child: _todaySchedule(data, entries, days),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                flex: 34,
                                child: Column(children: secondary),
                              ),
                            ],
                          )
                        else
                          _todaySchedule(data, entries, days),
                        const SizedBox(height: 14),
                        _qualityInsights(data, entries),
                        const SizedBox(height: 14),
                        if (!desktop) ...secondary,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
