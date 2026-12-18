import 'package:iraqi_school_timetable/services/auto_scheduler_service.dart';
import 'package:iraqi_school_timetable/services/preflight_inspection_service.dart';
import 'package:iraqi_school_timetable/services/section_time_domain_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iraqi_school_timetable/services/complete_schedule_solver.dart';
import 'package:iraqi_school_timetable/services/conflict_detection_service.dart';
import 'package:iraqi_school_timetable/services/lesson_swap_service.dart';

void main() {
  const teacher = 31;
  const substitute = 42;
  const subject = 7;
  const closedDay = 3;
  const partialDay = 2;
  final sections = <Map<String, Object?>>[
    {'id': 1, 'grade_id': 1, 'max_daily_lessons': 2},
  ];
  final days = <Map<String, Object?>>[
    for (var id = 1; id <= 5; id++) {'id': id, 'position': id - 1},
  ];
  final slots = <Map<String, Object?>>[
    for (var id = 1; id <= 2; id++)
      {'id': id, 'position': id - 1, 'kind': 'lesson', 'is_available': 1},
  ];
  final requirements = <Map<String, Object?>>[
    {
      'section_id': 1,
      'subject_id': subject,
      'weekly_lessons': 6,
      'allow_same_day': 1,
      'max_daily_lessons': 2,
    },
  ];
  final teachers = <Map<String, Object?>>[
    {'id': teacher, 'weekly_load': 6, 'max_daily_lessons': 2},
    {'id': substitute, 'weekly_load': 6, 'max_daily_lessons': 2},
  ];
  final availability = <Map<String, Object?>>[
    for (final slot in slots)
      {
        'teacher_id': teacher,
        'grade_id': 1,
        'subject_id': subject,
        'day_id': closedDay,
        'slot_id': slot['id'],
        'is_available': 0,
      },
    {
      'teacher_id': teacher,
      'day_id': partialDay,
      'slot_id': 1,
      'is_available': 0,
    },
  ];
  final input = <String, Object?>{
    'sections': sections,
    'days': days,
    'slots': slots,
    'requirements': requirements,
    'teachers': teachers,
    'qualifications': <Map<String, Object?>>[
      {'teacher_id': teacher, 'subject_id': subject},
    ],
    'availability': availability,
  };

  for (final enabled in [0, 1]) {
    test('whole-day block lifts repeat switch and daily cap ($enabled)', () {
      final original = {
        ...requirements.single,
        'weekly_lessons': 5,
        'allow_same_day': enabled,
        'max_daily_lessons': 1,
      };
      final blocked = enabled == 0
          ? availability
          : [
              for (final row in availability)
                {...row, 'subject_id': null, 'grade_id': null},
            ];
      final config = {
        ...input,
        'requirements': [original],
        'availability': blocked,
      };
      final solved = const CompleteScheduleSolver().solve(input: config);
      expect(solved.complete, isTrue);
      expect(solved.placements.map((r) => r['day_id']).toSet(), {1, 2, 4, 5});
      expect(solved.placements.length, 5);
      expect(const SectionTimeDomainFlow().inspect(config), isEmpty);
      final issues = const LessonSwapService().scan(config, solved.placements);
      expect(issues.where((e) => e.severity == 'خطأ مانع'), isEmpty);
      final reopened = {...config, 'availability': blocked.skip(1).toList()};
      expect(
        const LessonSwapService()
            .scan(reopened, solved.placements)
            .any((e) => e.type == 'تكرار المادة يومياً'),
        isTrue,
      );
      final alternative = {
        ...config,
        'qualifications': [
          for (final t in teachers)
            {'subject_id': subject, 'teacher_id': t['id']},
        ],
      };
      expect(
        const LessonSwapService()
            .scan(alternative, solved.placements)
            .any((e) => e.type == 'تكرار المادة يومياً'),
        isTrue,
      );
      expect(original['allow_same_day'], enabled);
      expect(original['max_daily_lessons'], 1);
    });
  }

  test(
    'preflight and automatic distribution agree for six lessons in four days',
    () {
      final req = [
        {...requirements.single, 'allow_same_day': 0, 'max_daily_lessons': 1},
      ];
      final qualifications = [
        {'teacher_id': teacher, 'subject_id': subject},
      ];
      final preflight = const PreflightInspectionService().inspect(
        sections: sections,
        requirements: req,
        teachers: teachers,
        qualifications: qualifications,
        subjects: [
          {'id': subject},
        ],
        days: days,
        slots: slots,
        availability: availability,
        teacherGrades: [],
        teacherSubjectGrades: [],
        currentEntries: [],
      );
      expect(
        preflight.findings.where((e) => e.code == 'requirement_rule_capacity'),
        isEmpty,
      );
      final result = const AutoSchedulerService().generate(
        sections: sections,
        requirements: req,
        teachers: teachers,
        qualifications: qualifications,
        days: days,
        slots: slots,
        teacherAvailability: availability,
      );
      expect(result.placements, hasLength(6));
      expect(result.placements.any((r) => r['day_id'] == closedDay), isFalse);
    },
  );

  test('full-day unavailability preserves weekly demand on the other days', () {
    final result = const CompleteScheduleSolver().solve(input: input);
    expect(result.complete, isTrue);
    expect(result.placements, hasLength(6));
    expect(result.placements.map((entry) => entry['day_id']).toSet(), {
      1,
      2,
      4,
      5,
    });
    final partial = result.placements
        .where((entry) => entry['day_id'] == partialDay)
        .single;
    expect(partial['slot_id'], 2);
    expect(
      const LessonSwapService()
          .scan(input, result.placements)
          .where((issue) => issue.severity == 'خطأ مانع'),
      isEmpty,
    );
  });

  test('an available qualified replacement keeps that day mandatory', () {
    final original = const CompleteScheduleSolver().solve(input: input);
    final withReplacement = {
      ...input,
      'qualifications': <Map<String, Object?>>[
        {'teacher_id': teacher, 'subject_id': subject},
        {'teacher_id': substitute, 'subject_id': subject},
      ],
    };
    final issues = const LessonSwapService().scan(
      withReplacement,
      original.placements,
    );
    expect(
      issues.where(
        (ConflictIssue issue) =>
            issue.type == 'توزيع المادة على كل أيام الأسبوع' &&
            issue.dayId == closedDay,
      ),
      hasLength(1),
    );
    final updated = const CompleteScheduleSolver().solve(
      input: withReplacement,
    );
    expect(updated.complete, isTrue);
    final restored = updated.placements.where(
      (entry) => entry['day_id'] == closedDay,
    );
    expect(restored, isNotEmpty);
    expect(
      restored.map((entry) => entry['teacher_id']),
      everyElement(substitute),
    );
  });

  test('restoring a period restores daily coverage for the same teacher', () {
    final original = const CompleteScheduleSolver().solve(input: input);
    final reopened = {
      ...input,
      'availability': availability
          .where((row) => row['day_id'] != closedDay || row['slot_id'] != 2)
          .toList(),
    };
    final issues = const LessonSwapService().scan(
      reopened,
      original.placements,
    );
    expect(
      issues.where(
        (issue) =>
            issue.type == 'توزيع المادة على كل أيام الأسبوع' &&
            issue.dayId == closedDay,
      ),
      hasLength(1),
    );
    final result = const CompleteScheduleSolver().solve(input: reopened);
    expect(result.complete, isTrue);
    expect(
      result.placements.singleWhere(
        (entry) => entry['day_id'] == closedDay,
      )['slot_id'],
      2,
    );
  });
}
