import '../core/timetable_palette.dart';
import 'reference_timetable_layout.dart';

typedef IndividualLesson = ({
  Map<String, Object?> entry,
  int period,
  String time,
  String detail,
  int? color,
});

/// Chronological agenda shared by the individual cards and all file formats.
class IndividualTimetableReport {
  IndividualTimetableReport({
    required ReferenceTimetableLayout layout,
    required this.teacher,
    Map<int, int> subjectColors = const {},
    bool showColors = true,
  }) {
    final sections = {
      for (final section in layout.sections) section['id']: section,
    };
    final periods = {
      for (final (index, slot) in layout.slots.indexed)
        slot['id']: (index + 1, slot),
    };
    final lessonsByDay = <Object?, List<IndividualLesson>>{};
    for (final entry in layout.entries) {
      final subject = '${entry['subject_name'] ?? 'مادة'}';
      final id = ReferenceTimetableLayout.number(entry['subject_id'], 1);
      final period = periods[entry['slot_id']];
      final section = sections[entry['section_id']];
      final detail = teacher
          ? section == null
                ? 'الشعبة ${entry['section_id']}'
                : layout.sectionTitle(section)
          : '${entry['teacher_name'] ?? 'غير مسند'}';
      (lessonsByDay[entry['day_id']] ??= []).add((
        entry: entry,
        period: period?.$1 ?? 0,
        time: layout.studioTime(period?.$2 ?? entry),
        detail: detail,
        color: showColors
            ? subjectColors[id] ?? TimetablePalette.studioTint(id, subject)
            : null,
      ));
    }
    days = [
      for (final day in layout.days)
        (
          name: '${day['name'] ?? ''}',
          lessons: (lessonsByDay[day['id']] ?? [])
            ..sort((a, b) => a.period.compareTo(b.period)),
        ),
    ];
  }

  final bool teacher;
  late final List<({String name, List<IndividualLesson> lessons})> days;

  List<List<String>> get rows => [
    ['اليوم', 'الحصة', 'الوقت', 'المادة', teacher ? 'الصف / الشعبة' : 'المعلم'],
    for (final day in days)
      if (day.lessons.isEmpty)
        [day.name, '—', '', 'لا توجد حصص', '']
      else
        for (final lesson in day.lessons)
          [
            day.name,
            ReferenceTimetableLayout.arabic(lesson.period),
            lesson.time,
            '${lesson.entry['subject_name'] ?? 'مادة'}',
            lesson.detail,
          ],
  ];

  List<int?> get rowColors => [
    null,
    for (final day in days)
      if (day.lessons.isEmpty)
        null
      else
        for (final lesson in day.lessons) lesson.color,
  ];
}
