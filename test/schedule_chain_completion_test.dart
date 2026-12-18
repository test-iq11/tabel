import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:iraqi_school_timetable/services/ejection_chain_repair.dart';
import 'package:iraqi_school_timetable/services/schedule_chain_completion.dart';
import 'package:iraqi_school_timetable/services/schedule_improvement_service.dart';
import 'package:iraqi_school_timetable/services/unified_schedule_service.dart';

Lesson _lesson(int subject, int day, {int teacher = 1}) => {
  'section_id': subject,
  'subject_id': subject,
  'day_id': day,
  'slot_id': 1,
  'teacher_id': teacher,
  'room_id': null,
};

Map<String, Object?> _chainSchool({bool alternativeTeacher = false}) {
  final daysForSubject = {
    1: [1],
    2: [1, 2],
    3: [2, 3],
    4: [3, 4],
  };
  return {
    'sections': [
      for (var subject = 1; subject <= 5; subject++)
        {
          'id': subject,
          'grade_id': 1,
          'max_daily_lessons': 1,
          'section_name': '$subject',
        },
    ],
    'requirements': [
      for (var subject = 1; subject <= 5; subject++)
        {
          'section_id': subject,
          'subject_id': subject,
          'weekly_lessons': 1,
          if (subject == 1) 'subject_name': 'الرياضيات',
        },
    ],
    'teachers': [
      for (var teacher = 1; teacher <= 3; teacher++)
        {'id': teacher, 'weekly_load': 4, 'max_daily_lessons': 1},
    ],
    'qualifications': [
      for (var subject = 1; subject <= 4; subject++)
        {'teacher_id': 1, 'subject_id': subject},
      {'teacher_id': 3, 'subject_id': 5},
      if (alternativeTeacher) {'teacher_id': 2, 'subject_id': 2},
    ],
    'days': [
      for (var day = 1; day <= 4; day++) {'id': day, 'position': day},
    ],
    'slots': [
      {'id': 1, 'position': 1, 'kind': 'lesson', 'is_available': 1},
    ],
    'teacherAvailability': [
      for (final entry in daysForSubject.entries)
        for (var day = 1; day <= 4; day++)
          if (!entry.value.contains(day))
            {
              'teacher_id': 1,
              'subject_id': entry.key,
              'day_id': day,
              'slot_id': 1,
              'is_available': 0,
            },
      if (alternativeTeacher)
        for (var day = 2; day <= 4; day++)
          {'teacher_id': 2, 'day_id': day, 'slot_id': 1, 'is_available': 0},
    ],
    'initialPlacements': [
      _lesson(2, 1),
      _lesson(3, 2),
      _lesson(4, 3),
      _lesson(5, 4, teacher: 3),
    ],
    'lockedPlacements': [_lesson(5, 4, teacher: 3)],
  };
}

List<Lesson> _insert(Map<String, Object?> input, {int moves = 3}) =>
    const ScheduleChainCompletion().complete(
      input: input,
      draft: rows(input['initialPlacements']),
      maxMoves: moves,
      nodeLimit: 4000,
      shouldStop: () => false,
    );

void main() {
  test(
    'fills the blocked math lesson by moving three linked lessons across days',
    () {
      final input = _chainSchool();
      final before = jsonEncode(input);
      expect(_insert(input, moves: 2), input['initialPlacements']);
      final completed = _insert(input);
      expect(
        completed,
        unorderedEquals([
          _lesson(1, 1),
          _lesson(2, 2),
          _lesson(3, 3),
          _lesson(4, 4),
          _lesson(5, 4, teacher: 3),
        ]),
      );
      expect(ScheduleImprovementService.valid(input, completed), isTrue);
      expect(jsonEncode(input), before);
    },
  );

  test('returns the original safe draft if a user lock blocks the chain', () {
    final input = _chainSchool();
    input['lockedPlacements'] = [_lesson(3, 2), _lesson(5, 4, teacher: 3)];
    expect(_insert(input), input['initialPlacements']);
  });

  test('tries an available substitute qualified for the blocking subject', () {
    final input = _chainSchool(alternativeTeacher: true);
    final completed = _insert(input, moves: 1);
    expect(completed, contains(equals(_lesson(2, 1, teacher: 2))));
    expect(completed, contains(equals(_lesson(1, 1))));
    expect(ScheduleImprovementService.valid(input, completed), isTrue);
  });

  test(
    'frees a weekly quota by moving a blocking lesson from a different day',
    () {
      final input = _chainSchool(alternativeTeacher: true);
      final teachers = rows(input['teachers']);
      teachers.first['weekly_load'] = 3;
      input['teachers'] = teachers;
      input['initialPlacements'] = [
        _lesson(2, 2),
        _lesson(3, 3),
        _lesson(4, 4),
        _lesson(5, 4, teacher: 3),
      ];
      final completed = _insert(input, moves: 1);
      expect(completed, contains(equals(_lesson(1, 1))));
      expect(completed, contains(equals(_lesson(2, 1, teacher: 2))));
      expect(ScheduleImprovementService.valid(input, completed), isTrue);
    },
  );

  test(
    'releases three separate quota blockers before restoring all lessons',
    () {
      final original = [
        for (var section = 2; section <= 4; section++)
          _lesson(section, section, teacher: 1),
      ];
      final incoming = _lesson(1, 1);
      bool valid(List<Lesson> rows) =>
          !rows.any((row) => row['section_id'] == 1) ||
          rows.where((row) => row['teacher_id'] == 1).length <= 1;
      List<Lesson>? solve(int maxMoves, [List<Lesson> locks = const []]) =>
          const EjectionChainRepair().insert(
            initial: original,
            missing: incoming,
            candidates: (row) => row['section_id'] == 1
                ? [row]
                : [
                    row,
                    {...row, 'teacher_id': 2},
                  ],
            partialValid: valid,
            locks: locks,
            maxNodes: 500,
            maxMoves: maxMoves,
            shouldStop: () => false,
          );
      expect(solve(2), isNull);
      expect(
        solve(3),
        unorderedEquals([
          incoming,
          for (final lesson in original) {...lesson, 'teacher_id': 2},
        ]),
      );
      expect(solve(3, [original.first]), isNull);
    },
  );

  test('deep mode attempts the chain before rebuilding the week', () {
    final input = _chainSchool();
    final events = <Map<String, Object?>>[];
    final result = const UnifiedScheduleService().generate(
      input: input,
      deepSearch: true,
      timeLimit: const Duration(seconds: 20),
      onProgress: events.add,
    );
    expect(result.complete, isTrue);
    expect(
      events.any(
        (event) => event['phase'] == 'deep_chain' && event['bestCount'] == 5,
      ),
      isTrue,
    );
    expect(events.any((event) => event['phase'] == 'deep_rebuild'), isFalse);
    expect(ScheduleImprovementService.valid(input, result.placements), isTrue);
  });

  test(
    'deep search distinguishes time limits from a proved locked conflict',
    () {
      final input = _chainSchool();
      final limited = const UnifiedScheduleService().generate(
        input: input,
        deepSearch: true,
        timeLimit: Duration.zero,
      );
      expect(limited.provenInfeasible, isFalse);
      expect(limited.searchLimitReached, isTrue);
      expect(
        limited.placements,
        unorderedEquals(rows(input['initialPlacements'])),
      );
      expect(limited.unscheduled, contains(contains('الرياضيات')));

      // This lesson must leave day two to allow the preceding linked move.
      input['lockedPlacements'] = [_lesson(3, 2), _lesson(5, 4, teacher: 3)];
      final blocked = const UnifiedScheduleService().generate(
        input: input,
        deepSearch: true,
        timeLimit: const Duration(seconds: 20),
      );
      expect(blocked.provenInfeasible, isTrue);
      expect(blocked.searchLimitReached, isFalse);
      expect(
        ScheduleImprovementService.keepsLocks(input, blocked.placements),
        isTrue,
      );
      expect(
        ScheduleImprovementService.validPartial(input, blocked.placements),
        isTrue,
      );
    },
  );
}
