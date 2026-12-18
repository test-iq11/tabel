import '../../core/timetable_ordering.dart';
import '../required_repeat_policy.dart';
import '../same_day_spacing_preference.dart';
import '../schedule_improvement_service.dart' as scheduling;
import '../school_timetable_policy.dart';
import '../teacher_assignment_policy.dart';
import '../teacher_availability_policy.dart';
import 'highs_native.dart';

class HighsScheduleResult {
  const HighsScheduleResult(
    this.status, {
    this.placements = const [],
    this.reason,
  });
  final HighsStatus status;
  final List<Map<String, Object?>> placements;
  final String? reason;
  bool get complete =>
      status == HighsStatus.feasible || status == HighsStatus.optimal;
}

/// One bounded MILP attempt. Placements are returned only after validation by
/// the same independent audit and conflict scanner used by the Dart engines.
class HighsScheduleService {
  const HighsScheduleService();

  HighsScheduleResult solve(
    Map<String, Object?> input, {
    required Duration timeLimit,
    int nodeLimit = 3000,
    int? session,
    String? profile,
    int? maxChangedSavedLessons,
  }) {
    final native = HighsNative.instance;
    if (native == null)
      return const HighsScheduleResult(HighsStatus.unavailable);
    if (timeLimit <= Duration.zero)
      return const HighsScheduleResult(HighsStatus.limit);
    final clock = Stopwatch()..start();
    final id = session ?? native.createSession();
    if (id == 0) return const HighsScheduleResult(HighsStatus.unavailable);
    try {
      final builder = _ScheduleModel(
        input,
        profile,
        () => clock.elapsed >= timeLimit,
        maxChangedSavedLessons,
      )..build();
      final (status, values) = native.solve(
        builder.model,
        session: id,
        timeLimit: timeLimit - clock.elapsed,
        nodeLimit: nodeLimit,
        firstFeasible: profile == null,
      );
      if (values.isEmpty) {
        return HighsScheduleResult(
          status,
          reason: status == HighsStatus.infeasible
              ? 'لا يمكن استيفاء الأنصبة وإتاحة المعلمين وحدود الفترات والتثبيت معًا.'
              : null,
        );
      }
      final board = [
        for (final (index, option) in builder.placements.indexed)
          if (values[index] > .5) option,
      ];
      if (!scheduling.ScheduleImprovementService.valid(input, board) ||
          !scheduling.ScheduleImprovementService.validPartial(input, board)) {
        return const HighsScheduleResult(
          HighsStatus.invalid,
          reason: 'رفض التدقيق المستقل نتيجة التحسين.',
        );
      }
      return HighsScheduleResult(status, placements: board);
    } on HighsModelLimit {
      return const HighsScheduleResult(HighsStatus.limit);
    } on HighsEmptyDomain catch (error) {
      return HighsScheduleResult(HighsStatus.infeasible, reason: error.reason);
    } on ArgumentError {
      return const HighsScheduleResult(HighsStatus.invalid);
    } on StateError {
      return const HighsScheduleResult(HighsStatus.invalid);
    } finally {
      if (session == null) native.closeSession(id);
    }
  }
}

typedef _Row = Map<String, Object?>;
typedef _Cell = (int, int, int);
typedef _Demand = (int, int);

class _ScheduleModel {
  _ScheduleModel(
    this.input,
    this.profile,
    this.expired,
    this.maxChangedSavedLessons,
  );

  final _Row input;
  final String? profile;
  final bool Function() expired;
  final int? maxChangedSavedLessons;
  final model = HighsModel();
  final placements = <_Row>[];
  final sectionCells = <_Cell, List<int>>{};
  final teacherCells = <_Cell, List<int>>{};
  final sectionDays = <(int, int), List<int>>{};
  final teacherDays = <(int, int), List<int>>{};
  final teacherWeek = <int, List<int>>{};
  final roomCells = <_Cell, List<int>>{};
  final subjectPeriod = <(int, int, int, int), List<int>>{};

  late final days =
      (rows('days').where((r) => n(r['is_active'], 1) == 1).toList()
        ..sort(TimetableOrdering.compare));
  late final allSlots =
      (rows('slots')
          .where((r) => r['kind'] == 'lesson' && n(r['is_available'], 1) == 1)
          .toList()
        ..sort(TimetableOrdering.compare));
  late final slots = allSlots.take(7).toList();
  late final teachers = byId(rows('teachers'));
  late final sections = byId(rows('sections'));
  late final blockedRows = rows('subjectBlockedSlots');
  late final blocked = {
    for (final row in blockedRows) (n(row['subject_id']), n(row['slot_id'])),
  };
  late final available = TeacherAvailabilityPolicy(
    scheduling.rows(input['teacherAvailability'] ?? input['availability']),
  );
  late final policy = TeacherAssignmentPolicy(
    qualifications: rows('qualifications'),
    teacherGrades: rows('teacherGrades'),
    teacherSubjectGrades: rows('teacherSubjectGrades'),
  );
  late final pins = byCell(rows('lockedPlacements'), strict: true);
  late final seed = byCell(rows('initialPlacements'));
  late final original = byCell(
    rows('comparisonPlacements').isEmpty
        ? rows('initialPlacements')
        : rows('comparisonPlacements'),
  );
  late final priorities = (input['softPriorities'] as Map?) ?? const {};
  late final morning = {
    for (final row in rows('subjectPreferences'))
      n(row['id'] ?? row['subject_id']): n(
        row['morning_priority'],
        1,
      ).clamp(1, 3),
  };

  void checkBudget() {
    if (expired()) throw const HighsModelLimit();
  }

  List<_Row> rows(String key) => scheduling.rows(input[key]);
  int n(Object? value, [int fallback = 0]) =>
      scheduling.number(value, fallback: fallback);
  int id(_Row row) => n(row['id']);
  _Cell cell(_Row row) =>
      (n(row['section_id']), n(row['day_id']), n(row['slot_id']));
  _Demand demand(_Row row) => (n(row['section_id']), n(row['subject_id']));
  bool lessonIs(_Row? row, int subject, int teacher) =>
      row != null &&
      n(row['subject_id']) == subject &&
      n(row['teacher_id']) == teacher;

  Map<int, _Row> byId(List<_Row> values) {
    final result = {for (final row in values) id(row): row};
    if (result.length != values.length || result.containsKey(0)) {
      throw ArgumentError('Duplicate or missing school IDs.');
    }
    return result;
  }

  Map<_Cell, _Row> byCell(List<_Row> values, {bool strict = false}) {
    final result = {for (final row in values) cell(row): row};
    if (strict && result.length != values.length) {
      throw ArgumentError('Duplicate pinned timetable cells.');
    }
    return result;
  }

  void build() {
    byId(days);
    byId(allSlots);
    final weeklyDemand = <int, int>{};
    final demands = <_Demand>{};
    final requirements = rows('requirements');
    if (sections.length * days.length * slots.length > 10000 ||
        requirements.length > 3000) {
      throw const HighsModelLimit();
    }
    for (final requirement in requirements) {
      final key = demand(requirement);
      final count = n(requirement['weekly_lessons'], -1);
      if (!sections.containsKey(key.$1) ||
          key.$2 <= 0 ||
          count < 0 ||
          count > 1000 ||
          !demands.add(key)) {
        throw ArgumentError('Invalid or duplicate weekly demand.');
      }
      weeklyDemand.update(key.$1, (v) => v + count, ifAbsent: () => count);
    }
    if (weeklyDemand.values.fold(0, (sum, value) => sum + value) > 3000) {
      throw const HighsModelLimit();
    }
    final sectionLimits = <(int, int), int>{};
    final periodLimits = <(int, int), int>{};
    for (final section in sections.entries) {
      for (final day in days) {
        final key = (section.key, id(day));
        sectionLimits[key] = SchoolTimetablePolicy.dailyLimit(
          section: section.value,
          day: day,
          activeDays: days,
          lessonSlots: allSlots,
          weeklyDemand: weeklyDemand[section.key] ?? 0,
        );
        periodLimits[key] = SchoolTimetablePolicy.periodLimit(
          section: section.value,
          day: day,
          activeDays: days,
          lessonSlots: allSlots,
          weeklyDemand: weeklyDemand[section.key] ?? 0,
        );
      }
    }
    final pinnedOptions = <_Cell, int>{};
    final minimumRetained = maxChangedSavedLessons == null
        ? 0
        : original.length - maxChangedSavedLessons!;
    final retainedOptions = <int>[];
    for (final requirement in requirements) {
      checkBudget();
      final weekly = n(requirement['weekly_lessons']);
      if (weekly == 0) continue;
      final (sectionId, subject) = demand(requirement);
      final section = sections[sectionId]!;
      final grade = n(section['grade_id']);
      final eligible = [
        for (final teacher in teachers.keys)
          if (policy.isSubjectQualified(teacher, subject) &&
              policy.isGradeAllowed(teacher, subject, grade))
            teacher,
      ];
      final rule = available.forRequirement(
        requirement: requirement,
        dayIds: days.map(id),
        lessonSlotIds: allSlots.map(id),
        eligibleTeacherIds: eligible,
        gradeId: grade,
      );
      final coverage = rule.coverageDays.toSet();
      final lateRepeat = RequiredRepeatPolicy.allowsLatePeriodRepeat(
        requirement: rule.requirement,
        section: section,
        activeDays: days,
        sectionWeeklyDemand: weeklyDemand[sectionId]!,
        lessonSlots: allSlots,
        subjectBlockedSlots: blockedRows,
      );
      final dailyLimit = n(rule.requirement['allow_same_day']) == 1
          ? n(rule.requirement['max_daily_lessons'], 2).clamp(1, 7)
          : lateRepeat
          ? 2
          : 1;
      final subjectName = requirement['subject_name'] ?? subject;
      final sectionName = requirement['section_name'] ?? sectionId;
      final eligibleWeek = <int>[];
      for (final day in days) {
        checkBudget();
        final dayId = id(day);
        final eligibleDay = <int>[];
        final early = <int>[];
        for (final (rank, slot) in slots.indexed) {
          final slotId = id(slot);
          final dayKey = (sectionId, dayId);
          if (rank >= periodLimits[dayKey]! ||
              (rank == 6 && sectionLimits[dayKey]! < 7) ||
              blocked.contains((subject, slotId)))
            continue;
          final at = (sectionId, dayId, slotId);
          final lock = pins[at];
          for (final teacher in eligible) {
            if ((lock != null && !lessonIs(lock, subject, teacher)) ||
                !available.isAvailable(
                  teacherId: teacher,
                  dayId: dayId,
                  slotId: slotId,
                  gradeId: grade,
                  subjectId: subject,
                ))
              continue;
            final previous = original[at];
            final saved = lessonIs(previous, subject, teacher)
                ? previous
                : null;
            final room = (lock ?? saved)?['room_id'];
            for (final optionRoom in [
              room,
              if (room != null && lock == null) null,
            ]) {
              final unchanged = saved != null && optionRoom == saved['room_id'];
              final teacherWeight = profile == null
                  ? 1.0
                  : switch (profile) {
                      'minimal_changes' => 1000000.0,
                      _ => 1.0,
                    };
              final morningPenalty = profile == 'balanced_subjects'
                  ? (((morning[subject] ?? 1) - 1) * rank * 2 +
                            (weekly >= 5 ? rank * .6 : 0))
                        .toDouble()
                  : 0.0;
              final variable = model.variable(
                weight: (unchanged ? -teacherWeight : 0.0) + morningPenalty,
                minimum: lock == null ? 0 : 1,
              );
              if (minimumRetained > 0 && unchanged) {
                retainedOptions.add(variable);
              }
              if (lock != null) pinnedOptions[at] = variable;
              placements.add(
                lock ??
                    {
                      'section_id': sectionId,
                      'subject_id': subject,
                      'teacher_id': teacher,
                      'day_id': dayId,
                      'slot_id': slotId,
                      'room_id': optionRoom,
                      'is_locked': 0,
                    },
              );
              final hint = seed[at];
              if (lessonIs(hint, subject, teacher) &&
                  optionRoom == hint?['room_id']) {
                model.hint.add(variable);
              }
              eligibleDay.add(variable);
              if (rank < 5) early.add(variable);
              (sectionCells[at] ??= []).add(variable);
              (teacherCells[(teacher, dayId, slotId)] ??= []).add(variable);
              (sectionDays[dayKey] ??= []).add(variable);
              (teacherDays[(teacher, dayId)] ??= []).add(variable);
              (teacherWeek[teacher] ??= []).add(variable);
              if (optionRoom != null) {
                (roomCells[(n(optionRoom), dayId, slotId)] ??= []).add(
                  variable,
                );
              }
              if (profile != null) {
                (subjectPeriod[(sectionId, subject, dayId, rank)] ??= []).add(
                  variable,
                );
              }
            }
          }
        }
        model.bound(
          eligibleDay,
          min: coverage.contains(dayId) ? 1 : 0,
          max: dailyLimit,
          reason:
              'مادة $subjectName في الشعبة $sectionName بلا فترة مسموحة يوم ${day['name'] ?? dayId}.',
        );
        if (lateRepeat) model.bound(early, max: 1);
        eligibleWeek.addAll(eligibleDay);
      }
      model.bound(
        eligibleWeek,
        min: weekly,
        max: weekly,
        reason:
            'لا توجد فترة ومعلم مؤهل ومتاح لمادة $subjectName في الشعبة $sectionName.',
      );
    }
    if (pinnedOptions.length != pins.length) {
      throw const HighsEmptyDomain(
        'تتعارض حصة مثبتة مع الإتاحة أو الصلاحيات أو حد الفترات.',
      );
    }
    if (minimumRetained > 0) {
      model.bound(
        retainedOptions,
        min: minimumRetained,
        reason: 'تتطلب هذه المسودة تغييرات تتجاوز نطاق الإصلاح القريب.',
      );
    }
    for (final cells in [sectionCells, teacherCells, roomCells]) {
      for (final variables in cells.values) {
        if (variables.length > 1) model.bound(variables, max: 1);
      }
    }
    for (final entry in sectionDays.entries) {
      model.bound(entry.value, max: sectionLimits[entry.key]);
    }
    _teacherLimits();
    if (profile != null) _quality();
    checkBudget();
    if (placements.isEmpty) throw ArgumentError('No timetable to optimize.');
  }

  List<int> atTeacher(int teacher, int day, int rank) =>
      teacherCells[(teacher, day, id(slots[rank]))] ?? const [];

  void _teacherLimits() {
    for (final teacher in teachers.entries) {
      checkBudget();
      final weekly = n(teacher.value['weekly_load']);
      final daily = n(teacher.value['max_daily_lessons']);
      final consecutive = n(teacher.value['max_consecutive_lessons']);
      if (weekly > 0)
        model.bound(teacherWeek[teacher.key] ?? const [], max: weekly);
      for (final day in days) {
        final dayId = id(day);
        if (daily > 0)
          model.bound(
            teacherDays[(teacher.key, dayId)] ?? const [],
            max: daily,
          );
        if (consecutive <= 0) continue;
        for (var start = 0; start + consecutive < slots.length; start++) {
          model.bound([
            for (var rank = start; rank <= start + consecutive; rank++)
              ...atTeacher(teacher.key, dayId, rank),
          ], max: consecutive);
        }
      }
    }
  }

  double weight(String key) => n(priorities[key], 2).clamp(1, 3).toDouble();

  void _quality() {
    // These linear penalties guide the search. Candidate selection uses the
    // app's existing comparison score, including its nonlinear worst-day terms.
    final gapScale = profile == 'teacher_gaps' ? 100.0 : 1.0;
    final balanceScale = profile == 'balanced_subjects' ? 30.0 : 1.0;
    final worstGaps = model.variable(
      weight: 100 * gapScale * weight('gaps'),
      maximum: slots.length,
    );
    for (final teacher in teachers.keys) {
      checkBudget();
      for (final day in days.map(id)) {
        final gaps = <int>[];
        for (var rank = 1; rank + 1 < slots.length; rank++) {
          final left = [
            for (var p = 0; p < rank; p++) atTeacher(teacher, day, p),
          ].where((v) => v.isNotEmpty).toList();
          final right = [
            for (var p = rank + 1; p < slots.length; p++)
              atTeacher(teacher, day, p),
          ].where((v) => v.isNotEmpty).toList();
          if (left.isEmpty || right.isEmpty) continue;
          final gap = model.variable(weight: 10 * gapScale * weight('gaps'));
          gaps.add(gap);
          final occupied = atTeacher(teacher, day, rank);
          for (final before in left) {
            for (final after in right) {
              model.row([
                for (final c in [...before, ...after]) (c, 1),
                for (final c in occupied) (c, -1),
                (gap, -1),
              ], max: 1);
            }
          }
        }
        if (gaps.isNotEmpty)
          model.row([
            for (final gap in gaps) (gap, 1),
            (worstGaps, -1),
          ], max: 0);
      }
    }
    for (final section in sections.keys) {
      checkBudget();
      final max = model.variable(
        weight: 50 * balanceScale * weight('balance'),
        maximum: slots.length,
      );
      final min = model.variable(
        weight: -50 * balanceScale * weight('balance'),
        maximum: slots.length,
      );
      for (final day in days.map(id)) {
        final choices = sectionDays[(section, day)] ?? const [];
        model.row([for (final c in choices) (c, 1), (max, -1)], max: 0);
        model.row([for (final c in choices) (c, 1), (min, -1)], min: 0);
      }
    }
    final nextDay = {
      for (var d = 0; d + 1 < days.length; d++) id(days[d]): id(days[d + 1]),
    };
    for (final entry in subjectPeriod.entries) {
      final (section, subject, day, rank) = entry.key;
      final next = subjectPeriod[(section, subject, nextDay[day] ?? 0, rank)];
      if (next == null) continue;
      final repeat = model.variable(weight: balanceScale * weight('spacing'));
      model.row([
        for (final c in [...entry.value, ...next]) (c, 1),
        (repeat, -1),
      ], max: 1);
    }
    if (profile != 'balanced_subjects') return;
    for (final entry in subjectPeriod.entries) {
      checkBudget();
      final (section, subject, day, rank) = entry.key;
      for (var later = rank + 1; later < slots.length; later++) {
        final next = subjectPeriod[(section, subject, day, later)];
        if (next == null) continue;
        final cost = SameDaySpacingPreference.cost(
          candidateRank: later,
          existingRanks: [rank],
        );
        if (cost == 0) continue;
        final repeat = model.variable(
          weight: (cost / 500) * balanceScale * weight('spacing'),
        );
        model.row([
          for (final c in [...entry.value, ...next]) (c, 1),
          (repeat, -1),
        ], max: 1);
      }
    }
  }
}
