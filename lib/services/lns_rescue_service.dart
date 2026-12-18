import 'auto_scheduler_service.dart';
import 'complete_schedule_solver.dart';
import 'schedule_improvement_service.dart';
import 'teacher_assignment_policy.dart';
import 'teacher_availability_policy.dart';

/// Repair only the blocking neighborhood first, then progressively release
/// connected sections and teachers. Temporary neighborhood pins never become
/// user locks or a proof that the unrestricted school problem is infeasible.
class LnsRescueService {
  const LnsRescueService();

  SchedulerResult rescue({
    required Map<String, Object?> input,
    required SchedulerResult seed,
    int nodeLimit = 24000,
    Duration timeLimit = const Duration(seconds: 15),
    void Function(SchedulerResult result, int round)? onImproved,
  }) {
    if (seed.placements.isEmpty || nodeLimit <= 0 || timeLimit <= Duration.zero)
      return seed;
    final clock = Stopwatch()..start();
    final requirements = _rows(input['requirements']);
    final qualifications = _rows(input['qualifications']);
    final activeDays = _rows(input['days'])
        .where((d) => _num(d['is_active'], fallback: 1) == 1)
        .map((d) => _num(d['id']))
        .toSet();
    final lessonSlots = _rows(input['slots'])
        .where(
          (s) =>
              s['kind'] == 'lesson' &&
              _num(s['is_available'], fallback: 1) == 1,
        )
        .map((s) => _num(s['id']))
        .toList();
    final teachers = _rows(input['teachers'])
        .map((t) => _num(t['id']))
        .toList();
    final gradeBySection = {
      for (final s in _rows(input['sections']))
        _num(s['id']): _num(s['grade_id']),
    };
    final assignment = TeacherAssignmentPolicy(
      qualifications: qualifications,
      teacherGrades: _rows(input['teacherGrades']),
      teacherSubjectGrades: _rows(input['teacherSubjectGrades']),
    );
    final availability = TeacherAvailabilityPolicy(
      _rows(input['teacherAvailability'] ?? input['availability']),
    );
    final originalLocks = _rows(input['lockedPlacements']);
    final lockKeys =
        originalLocks.map(ScheduleImprovementService.identity).toSet();
    bool validDraft(List<Map<String, Object?>> board) {
      final keys = board.map(ScheduleImprovementService.identity).toSet();
      return lockKeys.every(keys.contains) &&
          ScheduleImprovementService.validPartial(input, board);
    }
    bool validComplete(List<Map<String, Object?>> board) =>
        validDraft(board) && ScheduleImprovementService.valid(input, board);
    if (!validDraft(seed.placements) || validComplete(seed.placements))
      return seed;
    var best = seed;
    var explored = 0;

    String key(Map<String, Object?> row) =>
        '${_num(row['section_id'])}:${_num(row['subject_id'])}';
    final expected = <String, int>{};
    final coverage = <String, List<int>>{};
    for (final req in requirements) {
      expected[key(req)] =
          (expected[key(req)] ?? 0) + _num(req['weekly_lessons']);
      if (_num(req['weekly_lessons']) >= 5) {
        final subjectId = _num(req['subject_id']);
        final gradeId =
            gradeBySection[_num(req['section_id'])] ?? _num(req['grade_id']);
        coverage[key(req)] = availability.coverageDays(
          dayIds: activeDays,
          lessonSlotIds: lessonSlots,
          eligibleTeacherIds: teachers.where(
            (id) =>
                assignment.isSubjectQualified(id, subjectId) &&
                assignment.isGradeAllowed(id, subjectId, gradeId),
          ),
          gradeId: gradeId,
          subjectId: subjectId,
        );
      }
    }
    List<Map<String, Object?>> deficits(List<Map<String, Object?>> board) {
      final counts = <String, int>{};
      final covered = <String, Set<int>>{};
      for (final row in board) {
        final k = key(row);
        counts[k] = (counts[k] ?? 0) + 1;
        (covered[k] ??= <int>{}).add(_num(row['day_id']));
      }
      return requirements.where((r) {
        final k = key(r);
        return (counts[k] ?? 0) < (expected[k] ?? 0) ||
            !(coverage[k] ?? const []).every(
              (covered[k] ?? const <int>{}).contains,
            );
      }).toList();
    }
    int uncoveredDays(List<Map<String, Object?>> board) {
      var count = 0;
      for (final r in requirements) {
        if (_num(r['weekly_lessons']) < 5) continue;
        final days = board
            .where((e) => key(e) == key(r))
            .map((e) => _num(e['day_id']))
            .toSet();
        count += (coverage[key(r)] ?? const [])
            .where((d) => !days.contains(d))
            .length;
      }
      return count;
    }

    for (var round = 0; round < 3; round++) {
      final remaining = timeLimit - clock.elapsed;
      final remainingNodes = nodeLimit - explored;
      if (remaining <= Duration.zero || remainingNodes <= 0) break;
      final missing = deficits(best.placements);
      final affectedSections =
          missing.map((r) => _num(r['section_id'])).toSet();
      final affectedSubjects =
          missing.map((r) => _num(r['subject_id'])).toSet();
      final affectedTeachers = <int>{
        for (final q in qualifications)
          if (affectedSubjects.contains(_num(q['subject_id'])))
            _num(q['teacher_id']),
      };
      // Grow through the actual section/teacher graph only as needed.
      if (round >= 1) {
        for (final row in best.placements) {
          if (affectedTeachers.contains(_num(row['teacher_id']))) {
            affectedSections.add(_num(row['section_id']));
          }
        }
      }
      if (round >= 2) {
        for (final row in best.placements) {
          if (affectedSections.contains(_num(row['section_id']))) {
            affectedTeachers.add(_num(row['teacher_id']));
          }
        }
        for (final row in best.placements) {
          if (affectedTeachers.contains(_num(row['teacher_id']))) {
            affectedSections.add(_num(row['section_id']));
          }
        }
      }
      final pinned = <Map<String, Object?>>[...originalLocks];
      final pinnedKeys = <String>{...lockKeys};
      for (final row in best.placements) {
        // Round 0 releases the deficient sections and their candidate teachers.
        // Round 2 frees all remaining temporary pins if the graph is sparse.
        if (round == 2 ||
            affectedSections.contains(_num(row['section_id'])) ||
            affectedTeachers.contains(_num(row['teacher_id']))) continue;
        if (pinnedKeys.add(ScheduleImprovementService.identity(row))) {
          pinned.add(row);
        }
      }
      final roundsLeft = 3 - round;
      final budget = Duration(microseconds:
          (remaining.inMicroseconds ~/ roundsLeft).clamp(1, remaining.inMicroseconds).toInt());
      final nodes = (remainingNodes ~/ roundsLeft).clamp(1, remainingNodes).toInt();
      final exact = const CompleteScheduleSolver().solve(
        input: {
          ...input,
          'initialPlacements': best.placements,
          'lockedPlacements': pinned,
        },
        timeLimit: budget,
        nodeLimit: nodes,
      );
      explored += exact.exploredNodes;
      final board = exact.placements;
      if (!validDraft(board)) continue;
      final complete = validComplete(board);
      final better = complete ||
          board.length > best.placements.length ||
          (board.length == best.placements.length &&
              uncoveredDays(board) < uncoveredDays(best.placements));
      if (!better) continue;
      final missingDays = uncoveredDays(board);
      best = SchedulerResult(
        placements: board,
        unscheduled: complete
            ? const []
            : ['لم يكتمل البحث عن التوزيع بعد.'],
        dailySpreadIssues: missingDays == 0
            ? const []
            : ['توجد أيام ناقصة ضمن التوزيع الأسبوعي للمواد.'],
        requestedCount: seed.requestedCount,
        exploredNodes: seed.exploredNodes + explored,
        searchLimitReached: !complete,
      );
      onImproved?.call(best, round + 1);
      if (complete) return best;
    }
    return best;
  }
}

List<Map<String, Object?>> _rows(Object? value) => value is List
    ? value.map((row) => Map<String, Object?>.from(row as Map)).toList()
    : <Map<String, Object?>>[];

int _num(Object? v, {int fallback = 0}) =>
    v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
