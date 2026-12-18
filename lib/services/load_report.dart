/// Shared column meanings for the on-screen and printed versions.
enum LoadReportKind {
  subjects(
    'النصاب لكل صف ومادة',
    'أضف الصفوف والمواد في إعداد الجدول لعرض النصاب.',
  ),
  teachers(
    'النصاب الأسبوعي للمعلمين',
    'أضف المعلمين في إعداد الجدول لعرض أنصبتهم.',
  ),
  requirements('الحصص المطلوبة', 'حدّد الحصص المطلوبة للصفوف والمواد أولًا.');

  const LoadReportKind(this.title, this.emptyMessage);
  final String title, emptyMessage;

  int totalColumn(int count) => switch (this) {
    subjects => count - 1,
    teachers => 1,
    requirements => 3,
  };

  int highlightedColumn(int count) => switch (this) {
    subjects => count - 1,
    teachers => 2,
    requirements => 4,
  };

  LoadCell tone(int column, int count, String value) {
    if (highlightedColumn(count) == column) return LoadCell.highlight;
    final n = int.tryParse(value) ?? 0;
    if (this == teachers && column == 4 && n > 0) return LoadCell.over;
    if ((this == teachers && column == 3) ||
        (this == requirements && column == 5)) {
      if (n < 0) return LoadCell.over;
      if (n > 0) return LoadCell.remaining;
    }
    return LoadCell.normal;
  }
}

enum LoadCell { normal, highlight, remaining, over }

List<List<String>> teacherLoadRows(List<Map<String, Object?>> load) {
  const keys = [
    'target_load',
    'assigned_lessons',
    'remaining',
    'overload',
    'days_with_lessons',
    'gaps',
  ];
  final sums = {for (final key in keys) key: 0};
  final rows = <List<String>>[
    [
      'المعلم',
      'النصاب',
      'الموزع',
      'المتبقي',
      'الزيادة',
      'أيام التدريس',
      'الفجوات',
    ],
  ];
  for (final row in load) {
    for (final key in keys) {
      sums[key] = sums[key]! + _number(row[key]);
    }
    rows.add([
      '${row['teacher_name'] ?? ''}',
      for (final key in keys) '${_number(row[key])}',
    ]);
  }
  // Teaching days overlap between teachers. They have no school-wide sum.
  rows.add([
    'المجموع',
    for (final key in keys) key == 'days_with_lessons' ? '–' : '${sums[key]}',
  ]);
  return rows;
}

List<List<String>> requirementRows(
  List<Map<String, Object?>> requirements,
  List<Map<String, Object?>> entries,
) {
  final counts = <(Object?, Object?), int>{};
  for (final entry in entries) {
    counts.update(
      (entry['section_id'], entry['subject_id']),
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  final rows = <List<String>>[
    ['الصف', 'الشعبة', 'المادة', 'المطلوب', 'الموزع', 'المتبقي'],
  ];
  var requested = 0, assigned = 0, remaining = 0;
  for (final req in requirements) {
    final target = _number(req['weekly_lessons']);
    final actual = counts[(req['section_id'], req['subject_id'])] ?? 0;
    requested += target;
    assigned += actual;
    // Surplus in one subject does not fulfil another subject's deficit.
    if (target > actual) remaining += target - actual;
    rows.add([
      '${req['grade_name'] ?? ''}',
      '${req['section_name'] ?? ''}',
      '${req['subject_name'] ?? ''}',
      '$target',
      '$actual',
      '${target - actual}',
    ]);
  }
  rows.add(['المجموع', '', '', '$requested', '$assigned', '$remaining']);
  return rows;
}

int _number(Object? n) => n is num ? n.toInt() : int.tryParse('$n') ?? 0;
