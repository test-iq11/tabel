import '../core/timetable_ordering.dart';
import 'ejection_chain_repair.dart';
import 'schedule_improvement_service.dart';
import 'school_timetable_policy.dart';
import 'teacher_assignment_policy.dart';
import 'teacher_availability_policy.dart';

/// Completes a safe draft one missing lesson at a time. Each successful chain
/// moves the actual blocking lessons and keeps all the other assignments.
class ScheduleChainCompletion {
  const ScheduleChainCompletion();

  List<Lesson> complete({
    required Map<String, Object?> input,
    required List<Lesson> draft,
    required int maxMoves,
    required int nodeLimit,
    required bool Function() shouldStop,
    void Function(List<Lesson> placements, int nodes)? onImproved,
    void Function(int nodes)? onProgress,
  }) {
    if (draft.isEmpty || maxMoves < 0 || nodeLimit <= 0 || shouldStop())
      return draft;
    List<Lesson> read(String key) => rows(input[key]);
    final locks = read('lockedPlacements');
    bool safe(List<Lesson> entries) =>
        ScheduleImprovementService.keepsLocks(input, entries) &&
        ScheduleImprovementService.validPartial(input, entries);
    if (!safe(draft)) return draft;
    final domains = _ChainDomains(input, shouldStop);
    final requirements = read('requirements');
    var incumbent = draft;
    var visited = 0;
    var lastReport = 0;
    final needed = <(int, int), int>{};
    (int, int) key(Lesson row) =>
        (number(row['section_id']), number(row['subject_id']));
    for (final row in requirements) {
      needed[key(row)] = number(row['weekly_lessons']);
    }
    final requested = needed.values.fold(0, (total, count) => total + count);
    for (final row in incumbent) {
      needed.update(key(row), (count) => count - 1, ifAbsent: () => 0);
    }

    // Start with the requirement that has the fewest permitted choices. If its
    // neighborhood is stuck, another successful insertion may unlock it later.
    final targets = requirements.where((row) => needed[key(row)]! > 0).toList();
    for (final row in targets) {
      if (shouldStop()) return incumbent;
      domains.positions(key(row));
    }
    targets.sort(
      (a, b) => domains
          .positions(key(a))
          .length
          .compareTo(domains.positions(key(b)).length),
    );
    for (
      var index = 0;
      index < targets.length && !shouldStop() && visited < nodeLimit;
    ) {
      final target = targets[index];
      final requirement = key(target);
      if (needed[requirement]! <= 0 || domains.positions(requirement).isEmpty) {
        index++;
        continue;
      }
      final budget = ((nodeLimit - visited) ~/ (targets.length - index)).clamp(
        1,
        nodeLimit,
      );
      var attemptNodes = 0;
      final next = const EjectionChainRepair().insert(
        initial: incumbent,
        missing: {'section_id': requirement.$1, 'subject_id': requirement.$2},
        candidates: domains.forLesson,
        partialValid: (entries) =>
            ScheduleImprovementService.validPartial(input, entries),
        locks: locks,
        accept: (entries) =>
            entries.length < requested ||
            ScheduleImprovementService.valid(input, entries),
        maxMoves: maxMoves,
        maxNodes: budget,
        shouldStop: shouldStop,
        onNode: (count) {
          attemptNodes = count;
          if (visited + count >= lastReport + 32) {
            lastReport = visited + count;
            onProgress?.call(lastReport);
          }
        },
      );
      visited += attemptNodes;
      if (next == null) {
        index++;
        continue;
      }
      incumbent = next;
      needed[requirement] = needed[requirement]! - 1;
      onImproved?.call(incumbent, visited);
      index = 0;
    }
    onProgress?.call(visited);
    return incumbent;
  }
}

/// Static domains are cached by requirement. The chain and independent audit
/// apply teacher loads, collisions, same-day limits, and the actual user locks.
class _ChainDomains {
  _ChainDomains(Map<String, Object?> input, this.shouldStop)
    : days =
          rows(input['days'])
              .where((d) => number(d['is_active'], fallback: 1) == 1)
              .toList()
            ..sort(TimetableOrdering.compare),
      slots =
          rows(input['slots'])
              .where(
                (s) =>
                    s['kind'] == 'lesson' &&
                    number(s['is_available'], fallback: 1) == 1,
              )
              .toList()
            ..sort(TimetableOrdering.compare),
      sections = {
        for (final row in rows(input['sections'])) number(row['id']): row,
      },
      teachers = [for (final row in rows(input['teachers'])) number(row['id'])],
      blocked = {
        for (final row in rows(input['subjectBlockedSlots']))
          (number(row['subject_id']), number(row['slot_id'])),
      },
      assignment = TeacherAssignmentPolicy(
        qualifications: rows(input['qualifications']),
        teacherGrades: rows(input['teacherGrades']),
        teacherSubjectGrades: rows(input['teacherSubjectGrades']),
      ),
      availability = TeacherAvailabilityPolicy(
        rows(input['teacherAvailability'] ?? input['availability']),
      ) {
    for (final req in rows(input['requirements'])) {
      demand.update(
        number(req['section_id']),
        (count) => count + number(req['weekly_lessons']),
        ifAbsent: () => number(req['weekly_lessons']),
      );
    }
  }

  final bool Function() shouldStop;
  final List<Lesson> days, slots;
  final Map<int, Lesson> sections;
  final List<int> teachers;
  final Set<(int, int)> blocked;
  final TeacherAssignmentPolicy assignment;
  final TeacherAvailabilityPolicy availability;
  final demand = <int, int>{};
  final cache = <(int, int), List<({int teacher, int day, int slot})>>{};

  List<({int teacher, int day, int slot})> positions((int, int) requirement) =>
      cache.putIfAbsent(requirement, () {
        final (sectionId, subject) = requirement;
        final section = sections[sectionId];
        if (section == null) return [];
        final grade = number(section['grade_id']);
        final qualified = teachers
            .where(
              (teacher) =>
                  assignment.isSubjectQualified(teacher, subject) &&
                  assignment.isGradeAllowed(teacher, subject, grade),
            )
            .toList();
        final result = <({int teacher, int day, int slot})>[];
        for (final day in days) {
          if (shouldStop()) break;
          final dayId = number(day['id']);
          final limit = SchoolTimetablePolicy.periodLimit(
            section: section,
            day: day,
            activeDays: days,
            lessonSlots: slots,
            weeklyDemand: demand[sectionId] ?? 0,
          );
          for (final slot in slots.take(limit)) {
            final slotId = number(slot['id']);
            if (blocked.contains((subject, slotId))) continue;
            for (final teacher in qualified) {
              if (availability.isAvailable(
                teacherId: teacher,
                dayId: dayId,
                slotId: slotId,
                gradeId: grade,
                subjectId: subject,
              )) {
                result.add((teacher: teacher, day: dayId, slot: slotId));
              }
            }
          }
        }
        return result;
      });

  Iterable<Lesson> forLesson(Lesson lesson) sync* {
    final section = number(lesson['section_id']),
        subject = number(lesson['subject_id']);
    for (final position in positions((section, subject))) {
      if (shouldStop()) return;
      yield {
        'section_id': section,
        'subject_id': subject,
        'room_id': lesson['room_id'],
        'teacher_id': position.teacher,
        'day_id': position.day,
        'slot_id': position.slot,
      };
    }
  }
}
