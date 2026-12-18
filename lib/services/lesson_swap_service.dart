import 'conflict_detection_service.dart';

/// A swap exchanges the complete lesson payload; cell IDs and pins stay put.
class LessonSwapService {
  const LessonSwapService();
  static const payload = ['subject_id', 'teacher_id', 'room_id'];
  static const identity = [
    'id',
    'version_id',
    'section_id',
    'day_id',
    'slot_id',
    ...payload,
    'is_locked',
  ];

  List<Map<String, Object?>> proposed(
    List<Map<String, Object?>> board,
    Map<String, Object?> first,
    Map<String, Object?> second,
  ) => [
    for (final row in board)
      if (row['id'] == first['id'])
        {...row, for (final key in payload) key: second[key]}
      else if (row['id'] == second['id'])
        {...row, for (final key in payload) key: first[key]}
      else
        row,
  ];

  List<ConflictIssue> scan(
    Map<String, Object?> data,
    List<Map<String, Object?>> entries,
  ) {
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List? ?? const []).cast<Map<String, Object?>>();
    final names = {
      for (final table in ['teachers', 'subjects', 'days', 'slots'])
        table: {for (final row in rows(table)) row['id']: row['name']},
    };
    Object name(String table, Object? id) => names[table]?[id] ?? id ?? '';
    return const ConflictDetectionService().scan(
      entries: [
        for (final row in entries)
          {
            for (final e in row.entries)
              if (!e.key.endsWith('_name')) e.key: e.value,
            'teacher_name': name('teachers', row['teacher_id']),
            'subject_name': name('subjects', row['subject_id']),
            'day_name': name('days', row['day_id']),
            'slot_name': name('slots', row['slot_id']),
          },
      ],
      sections: rows('sections'),
      requirements: rows('requirements'),
      teachers: rows('teachers'),
      qualifications: rows('qualifications'),
      teacherGrades: rows('teacherGrades'),
      teacherSubjectGrades: rows('teacherSubjectGrades'),
      days: rows('days'),
      slots: rows('slots'),
      subjectBlockedSlots: rows('subjectBlockedSlots'),
      teacherAvailability: rows('availability'),
    );
  }

  static String issueKey(ConflictIssue i) =>
      '${i.type}:${i.message}:${i.sectionId}:${i.teacherId}:${i.subjectId}:${i.dayId}:${i.slotId}';

  /// Constant-time preview; never present it as a validated safe swap.
  /// [validate] performs the full conflict scan before the database commit.
  String? validateShape(
    Map<String, Object?> first,
    Map<String, Object?> second,
  ) {
    if (first['id'] == second['id']) return 'اختر حصتين مختلفتين.';
    if (first['subject_id'] == second['subject_id']) {
      return 'اختر مادة مختلفة؛ لا يمكن تبديل المادة مع نفسها حتى في يوم آخر.';
    }
    if (first['version_id'] != second['version_id']) {
      return 'تغيرت النسخة النشطة؛ حدّث الجدول.';
    }
    if (first['section_id'] != second['section_id']) {
      return 'اختر الحصة الثانية من الصف والشعبة نفسيهما حتى يبقى نصاب المواد محفوظاً.';
    }
    if (first['is_locked'] == 1 || second['is_locked'] == 1) {
      return 'إحدى الحصتين مقفلة. اضغط عليها مطولاً لفتح القفل أولاً.';
    }
    return null;
  }

  /// Return only substitutions that pass the same hard-constraint validator
  /// used by the database; these are suggestions, not automatic changes.
  List<Map<String, Object?>> safeAlternatives(
    Map<String, Object?> data,
    Map<String, Object?> selected, {
    int limit = 4,
  }) {
    if (limit <= 0) return const [];
    final board = (data['entries'] as List).cast<Map<String, Object?>>();
    final candidates = board
        .where(
          (entry) =>
              entry['id'] != selected['id'] &&
              validateShape(selected, entry) == null,
        )
        .toList();
    // Start with the same day, then the nearest period: minimal intervention.
    int distance(Map<String, Object?> entry) {
      final sameDay = entry['day_id'] == selected['day_id'];
      final a = entry['slot_id'] is num ? (entry['slot_id'] as num).toInt() : 0;
      final b = selected['slot_id'] is num
          ? (selected['slot_id'] as num).toInt()
          : 0;
      return (sameDay ? 0 : 100) + (a - b).abs();
    }

    candidates.sort((a, b) => distance(a).compareTo(distance(b)));
    final accepted = <Map<String, Object?>>[];
    final reasons = targetReasons(data, selected, candidates: candidates);
    for (final entry in candidates) {
      if (reasons.containsKey(entry['id']) && reasons[entry['id']] == null) {
        accepted.add(entry);
      }
      if (accepted.length >= limit) break;
    }
    return accepted;
  }

  String? validate(
    Map<String, Object?> data,
    Map<String, Object?> first,
    Map<String, Object?> second,
  ) {
    final structuralReason = validateShape(first, second);
    if (structuralReason != null) return structuralReason;
    final board = (data['entries'] as List).cast<Map<String, Object?>>();
    return _constraintReason(
      data,
      board,
      first,
      second,
      _baseline(data, board),
    );
  }

  /// Classifies every occupied target in the supported section using the same
  /// simulation as the transactional commit. There is no empty-cell move.
  Map<Object?, String?> targetReasons(
    Map<String, Object?> data,
    Map<String, Object?> selected, {
    Iterable<Map<String, Object?>>? candidates,
  }) {
    final board = (data['entries'] as List).cast<Map<String, Object?>>();
    final baseline = _baseline(data, board);
    return {
      for (final candidate in candidates ?? board)
        if (candidate['id'] != selected['id'] &&
            candidate['section_id'] == selected['section_id'])
          candidate['id']:
              validateShape(selected, candidate) ??
              _constraintReason(data, board, selected, candidate, baseline),
    };
  }

  Map<String, int> _baseline(
    Map<String, Object?> data,
    List<Map<String, Object?>> board,
  ) {
    final result = <String, int>{};
    for (final issue in scan(data, board)) {
      if (issue.severity != 'خطأ مانع') continue;
      result.update(issueKey(issue), (count) => count + 1, ifAbsent: () => 1);
    }
    return result;
  }

  String? _constraintReason(
    Map<String, Object?> data,
    List<Map<String, Object?>> board,
    Map<String, Object?> first,
    Map<String, Object?> second,
    Map<String, int> original,
  ) {
    final baseline = Map<String, int>.from(original);
    final issues = scan(data, proposed(board, first, second));
    for (final issue in issues) {
      // Manual swaps are blocked only by newly introduced hard violations.
      // Advisory warnings (e.g. distribution balance and preferred repeat
      // timing) must not cause an otherwise safe same-class swap to fail.
      if (issue.severity != 'خطأ مانع') continue;
      final k = issueKey(issue);
      if ((baseline[k] ?? 0) == 0) {
        return '${issue.type}: ${issue.message}'
            '${issue.suggestion == null ? '' : '\nالحل المقترح: ${issue.suggestion}'}';
      }
      baseline[k] = baseline[k]! - 1;
    }
    return null;
  }
}
