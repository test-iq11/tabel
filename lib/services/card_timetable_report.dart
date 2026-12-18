import '../core/timetable_palette.dart';
import 'reference_timetable_layout.dart';

typedef ReportLesson = ({
  Map<String, Object?> entry,
  String subject,
  String detail,
  int color,
});

typedef ReportCell = ({String label, List<ReportLesson> lessons});

/// Logical RTL cells used by on-screen reports and every export format.
class CardTimetableReport {
  CardTimetableReport(this.heading, this.cells, {this.separatesDays = false});

  factory CardTimetableReport.individual(
    ReferenceTimetableLayout layout,
    StudioReportDetails heading, {
    required bool teacher,
    Map<int, int> subjectColors = const {},
  }) {
    final sections = {for (final row in layout.sections) row['id']: row};
    final byCell = <(Object?, Object?), List<ReportLesson>>{};
    for (final row in layout.entries) {
      final section = sections[row['section_id']];
      final detail = teacher && section != null
          ? layout.sectionTitle(section)
          : '${row['teacher_name'] ?? 'غير مسند'}';
      (byCell[(row['day_id'], row['slot_id'])] ??= []).add(
        _lesson(row, detail, subjectColors),
      );
    }
    return CardTimetableReport(heading, [
      [
        _cell('الحصة / الوقت'),
        for (final day in layout.days) _cell('${day['name']}'),
      ],
      for (final slot in layout.slots)
        [
          _cell(_period(layout, slot)),
          for (final day in layout.days)
            _cell('', byCell[(day['id'], slot['id'])] ?? const []),
        ],
    ]);
  }

  factory CardTimetableReport.school(
    ReferenceTimetableLayout layout,
    StudioReportDetails heading, {
    Map<int, int> subjectColors = const {},
  }) {
    return CardTimetableReport(heading, [
      [
        _cell('اليوم'),
        _cell('الحصة / الوقت'),
        for (final section in layout.sections)
          _cell(layout.sectionTitle(section)),
      ],
      for (final day in layout.days)
        for (final slot in layout.periodsForDay(day, layout.sections))
          [
            _cell('${day['name']}'),
            _cell(_period(layout, slot)),
            for (final section in layout.sections)
              _cell('', [
                for (final row in layout.entriesAt(section, day, slot))
                  _lesson(
                    row,
                    '${row['teacher_name'] ?? 'غير مسند'}',
                    subjectColors,
                  ),
              ]),
          ],
    ], separatesDays: true);
  }

  static const headerFraction = .10;
  static const footerFraction = .035;

  final StudioReportDetails heading;
  final List<List<ReportCell>> cells;
  final bool separatesDays;

  bool startsDay(int row) =>
      separatesDays &&
      row > 1 &&
      cells[row].first.label != cells[row - 1].first.label;

  List<List<String>> get rows => [
    for (final row in cells)
      [
        for (final cell in row)
          if (cell.label.isNotEmpty)
            cell.label
          else if (cell.lessons.isEmpty)
            '—'
          else
            cell.lessons
                .map((lesson) => '${lesson.subject}\n${lesson.detail}')
                .join('\n'),
      ],
  ];

  List<List<int?>> get colors => [
    for (final row in cells)
      [for (final cell in row) cell.lessons.firstOrNull?.color],
  ];

  static ReportCell _cell(
    String label, [
    List<ReportLesson> lessons = const [],
  ]) => (label: label, lessons: lessons);

  static String _period(
    ReferenceTimetableLayout layout,
    Map<String, Object?> slot,
  ) => [
    ReferenceTimetableLayout.arabic(layout.lessonNumber(slot)),
    layout.studioTime(slot),
  ].where((label) => label.isNotEmpty).join('\n');

  static ReportLesson _lesson(
    Map<String, Object?> row,
    String detail,
    Map<int, int> subjectColors,
  ) {
    final subject = '${row['subject_name'] ?? 'مادة'}';
    final id = ReferenceTimetableLayout.number(row['subject_id'], 1);
    return (
      entry: row,
      subject: subject,
      detail: detail,
      color: subjectColors[id] ?? TimetablePalette.studioTint(id, subject),
    );
  }
}
