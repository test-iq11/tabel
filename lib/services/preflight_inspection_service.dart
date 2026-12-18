import 'teacher_availability_policy.dart';
import '../core/timetable_ordering.dart';
import 'conflict_detection_service.dart';
import 'teacher_assignment_policy.dart';
import 'required_repeat_policy.dart';
import 'school_timetable_policy.dart';

class PreflightFinding {
  const PreflightFinding({
    required this.code,
    required this.title,
    required this.message,
    required this.recommendation,
    this.blocking = false,
    this.category = 'الإعدادات',
  });

  final String code;
  final String title;
  final String message;
  final String recommendation;
  final bool blocking;
  final String category;
}

class PreflightResult {
  const PreflightResult(this.findings);
  final List<PreflightFinding> findings;
  bool get canStart => !findings.any((finding) => finding.blocking);
  int get blockers => findings.where((finding) => finding.blocking).length;
  int get warnings => findings.where((finding) => !finding.blocking).length;
}

/// Checks configuration before the scheduler performs an expensive search.
/// It never changes school data and deliberately distinguishes fatal setup
/// omissions from recoverable problems that can yield a partial draft.
class PreflightInspectionService {
  const PreflightInspectionService();

  PreflightResult inspect({
    required List<Map<String, Object?>> sections,
    required List<Map<String, Object?>> requirements,
    required List<Map<String, Object?>> teachers,
    required List<Map<String, Object?>> subjects,
    required List<Map<String, Object?>> qualifications,
    required List<Map<String, Object?>> teacherGrades,
    required List<Map<String, Object?>> teacherSubjectGrades,
    required List<Map<String, Object?>> days,
    required List<Map<String, Object?>> slots,
    required List<Map<String, Object?>> currentEntries,
    List<Map<String, Object?>> availability = const [],
    List<Map<String, Object?>> subjectBlockedSlots = const [],
  }) {
    final out = <PreflightFinding>[];
    final activeDays = days
        .where((d) => _int(d['is_active'], fallback: 1) == 1)
        .toList();
    final lessonSlots =
        slots
            .where(
              (s) =>
                  s['kind'] == 'lesson' &&
                  _int(s['is_available'], fallback: 1) == 1,
            )
            .toList()
          ..sort((a, b) => TimetableOrdering.compare(a, b));
    final sectionById = {for (final row in sections) _int(row['id']): row};
    final subjectById = {for (final row in subjects) _int(row['id']): row};
    final policy = TeacherAssignmentPolicy(
      qualifications: qualifications,
      teacherGrades: teacherGrades,
      teacherSubjectGrades: teacherSubjectGrades,
    );

    void add(
      String code,
      String title,
      String message,
      String recommendation, {
      bool blocking = false,
      String category = 'الإعدادات',
    }) {
      out.add(
        PreflightFinding(
          code: code,
          title: title,
          message: message,
          recommendation: recommendation,
          blocking: blocking,
          category: category,
        ),
      );
    }

    if (sections.isEmpty) {
      add(
        'no_sections',
        'لا توجد شعب',
        'لم تُسجّل أي شعبة في المدرسة.',
        'أضف الصفوف والشعب من إدارة البيانات قبل تشغيل التوزيع.',
        blocking: true,
      );
    }
    if (activeDays.isEmpty) {
      add(
        'no_days',
        'لا توجد أيام دوام فعّالة',
        'لا يوجد يوم دوام فعّال يمكن توزيع الحصص عليه.',
        'فعّل أيام الدوام المطلوبة في إعدادات المدرسة.',
        blocking: true,
      );
    }
    if (lessonSlots.isEmpty) {
      add(
        'no_slots',
        'لا توجد فترات تدريس متاحة',
        'لا توجد فترة من نوع حصة ومفعّلة للتدريس.',
        'أضف الفترات الدراسية أو فعّل الفترات الموجودة.',
        blocking: true,
      );
    }
    if (teachers.isEmpty) {
      add(
        'no_teachers',
        'لا يوجد معلمون',
        'قائمة المعلمين فارغة، ولذلك لن يمكن إسناد الحصص.',
        'أضف المعلمين وسجّل المواد التي يدرّسونها.',
        blocking: false,
      );
    }
    if (requirements.isEmpty) {
      add(
        'no_requirements',
        'الحصص المطلوبة غير مسجلة',
        'لم تُسجّل أي متطلبات أسبوعية للمواد والشعب.',
        'أكمل «البيانات > الحصص المطلوبة». يمكن التوزيع اليدوي، لكن لا يمكن إنشاء توزيع آلي مفيد.',
        blocking: true,
      );
    }

    final qualifiedTeacherIds = qualifications
        .map((row) => _int(row['teacher_id']))
        .toSet();
    for (final teacher in teachers) {
      final teacherId = _int(teacher['id']);
      final teacherName = '${teacher['name'] ?? 'المعلم $teacherId'}';
      if (!qualifiedTeacherIds.contains(teacherId)) {
        add(
          'teacher_without_subjects',
          'معلم بلا اختصاصات مسجلة',
          '$teacherName لا يملك أي مادة مسجلة ضمن اختصاصاته، لذلك لن يمكن إسناد حصص إليه.',
          'افتح «البيانات > المعلمون» وسجّل المواد التي يدرّسها فعلياً، ثم حدّد الصفوف المسموحة لكل مادة.',
          category: 'إعداد المعلمين',
        );
      }
      if (_int(teacher['weekly_load']) <= 0) {
        add(
          'teacher_without_weekly_load',
          'النصاب الأسبوعي للمعلم غير محدد',
          'لم يُضبط نصاب أسبوعي موجب للمعلم $teacherName. قد يوزع عليه المحرك حصصاً، لكن تقرير النصاب لن يستطيع مقارنة التوزيع بهدف صحيح.',
          'أدخل النصاب الأسبوعي المعتمد لهذا المعلم من «البيانات > المعلمون»، أو اترك الملاحظة ظاهرة إذا كان النصاب غير معتمد بعد.',
          category: 'إعداد المعلمين',
        );
      }
    }

    final reqBySection = <int, List<Map<String, Object?>>>{};
    final requirementsByKey = <String, List<Map<String, Object?>>>{};
    for (final req in requirements) {
      final sectionId = _int(req['section_id']);
      final subjectId = _int(req['subject_id']);
      (reqBySection[sectionId] ??= <Map<String, Object?>>[]).add(req);
      (requirementsByKey['$sectionId:$subjectId'] ??= <Map<String, Object?>>[])
          .add(req);
      final rawWeekly = _int(req['weekly_lessons']);
      if (rawWeekly < 0) {
        add(
          'negative_weekly_lessons',
          'عدد حصص أسبوعي غير صالح',
          'متطلب الشعبة $sectionId والمادة $subjectId يحتوي على عدد حصص سالب ($rawWeekly).',
          'افتح «البيانات > الحصص المطلوبة» وصحح العدد إلى صفر أو عدد موجب.',
          blocking: true,
          category: 'سلامة البيانات',
        );
      }
    }
    for (final item in requirementsByKey.entries) {
      if (item.value.length < 2) continue;
      final first = item.value.first;
      final sectionName =
          '${first['grade_name'] ?? 'الصف غير المحدد'}، الشعبة ${first['section_name'] ?? item.key.split(':').first}';
      final subjectName =
          '${first['subject_name'] ?? 'المادة ${item.key.split(':').last}'}';
      final count = item.value.fold<int>(
        0,
        (sum, row) => sum + _int(row['weekly_lessons']),
      );
      add(
        'duplicate_section_subject_requirement',
        'متطلب مادة مكرر للشعبة',
        '$sectionName: توجد ${item.value.length} سجلات متكررة للمادة $subjectName، ومجموع أعدادها $count حصة أسبوعياً. قد يؤدي ذلك إلى تكرار الحصص أو تضارب هدف التوزيع.',
        'احتفظ بسجل واحد فقط لكل مادة داخل الشعبة، واجمع العدد الأسبوعي الصحيح فيه ثم أعد الفحص.',
        blocking: true,
        category: 'سلامة البيانات',
      );
    }
    final activeDayCount = activeDays.length;
    final availableSlotCount = lessonSlots.length;
    for (final section in sections) {
      final id = _int(section['id']);
      final sectionRequirements =
          reqBySection[id] ?? const <Map<String, Object?>>[];
      if (sectionRequirements.isEmpty) {
        add(
          'section_without_requirements',
          'شعبة بلا متطلبات',
          'لم تُسجّل حصص أسبوعية مطلوبة للصف ${section['grade_name'] ?? ''}، الشعبة ${section['section_name'] ?? id}.',
          'أضف المواد وعدد حصصها الأسبوعية لهذه الشعبة.',
        );
      }
      final weeklyTotal = sectionRequirements.fold<int>(
        0,
        (sum, req) => sum + _int(req['weekly_lessons']),
      );
      final weeklyCapacity = SchoolTimetablePolicy.weeklyCapacity(
        section: section,
        activeDays: activeDays,
        lessonSlots: lessonSlots,
        weeklyDemand: weeklyTotal,
      );
      if (weeklyTotal > weeklyCapacity &&
          activeDayCount > 0 &&
          availableSlotCount > 0) {
        add(
          'section_over_capacity',
          'مجموع متطلبات الشعبة يتجاوز السعة',
          'الصف ${section['grade_name'] ?? ''}، الشعبة ${section['section_name'] ?? id}: مجموع المطلوب $weeklyTotal حصة أسبوعياً، لكن السعة الحالية $weeklyCapacity فقط.',
          'راجع مجموع الحصص المطلوبة والفترات المتاحة والحد اليومي. الحصة السابعة محصورة بالصف السادس يوم الأحد عند الحاجة، مع وجود سبع فترات مفعّلة، ولا يلزم رفع الحد اليومي المعتاد عن ست حصص. لا يعدّل الفاحص النصاب تلقائياً.',
          category: 'السعة',
        );
      }
    }

    final activeSubjectBlocked = <String>{
      for (final row in subjectBlockedSlots)
        '${_int(row['subject_id'])}:${_int(row['slot_id'])}',
    };
    final availabilityPolicy = TeacherAvailabilityPolicy(availability);

    int sectionWeeklyDemand(int sectionId) =>
        (reqBySection[sectionId] ?? const <Map<String, Object?>>[]).fold<int>(
          0,
          (sum, row) =>
              sum + _int(row['weekly_lessons']).clamp(0, 1000).toInt(),
        );

    bool hasNecessaryLateRepeat(Map<String, Object?> requirement) {
      final sectionId = _int(requirement['section_id']);
      final section = sectionById[sectionId];
      if (section == null) return false;
      return RequiredRepeatPolicy.allowsLatePeriodRepeat(
        requirement: requirement,
        section: section,
        activeDays: activeDays,
        sectionWeeklyDemand: sectionWeeklyDemand(sectionId),
        lessonSlots: lessonSlots,
        subjectBlockedSlots: subjectBlockedSlots,
      );
    }

    final forcedWeeklyDemandByTeacher = <int, int>{};
    final forcedTeacherNames = <int, String>{};
    for (final req in requirements) {
      final weekly = _int(req['weekly_lessons']);
      if (weekly <= 0) continue;
      final sectionId = _int(req['section_id']);
      final subjectId = _int(req['subject_id']);
      final section = sectionById[sectionId];
      final subject = subjectById[subjectId];
      final sectionName =
          '${req['grade_name'] ?? section?['grade_name'] ?? 'صف غير محدد'}، الشعبة ${req['section_name'] ?? section?['section_name'] ?? sectionId}';
      final subjectName =
          '${req['subject_name'] ?? subject?['name'] ?? 'المادة $subjectId'}';

      if (section == null) {
        add(
          'orphan_section_requirement',
          'متطلب مرتبط بشعبة غير موجودة',
          'متطلب مادة $subjectName يشير إلى شعبة غير موجودة في قاعدة البيانات.',
          'راجع سجل الحصص المطلوبة وأعد ربط المتطلب بشعبة موجودة.',
          category: 'سلامة البيانات',
        );
        continue;
      }
      if (subject == null) {
        add(
          'orphan_subject_requirement',
          'متطلب مرتبط بمادة غير موجودة',
          'متطلب $sectionName يشير إلى مادة غير موجودة.',
          'اختر مادة موجودة أو أصلح بيانات المتطلب.',
          category: 'سلامة البيانات',
        );
        continue;
      }

      final weeklyCapacity = SchoolTimetablePolicy.weeklyCapacity(
        section: section,
        activeDays: activeDays,
        lessonSlots: lessonSlots,
        weeklyDemand: sectionWeeklyDemand(sectionId),
      );
      if (activeDayCount > 0 &&
          availableSlotCount > 0 &&
          weekly > weeklyCapacity) {
        add(
          'requirement_over_capacity',
          'متطلبات المادة تتجاوز السعة الأسبوعية للشعبة',
          '$sectionName، مادة $subjectName: المطلوب $weekly حصة أسبوعياً، بينما السعة العامة للشعبة وفق الأيام والفترات والحد اليومي الحالي $weeklyCapacity فقط.',
          'راجع عدد الحصص المطلوبة، وأيام الدوام، والفترات المتاحة والحد اليومي للشعبة. لا يغيّر الفاحص هذه الإعدادات تلقائياً.',
          category: 'السعة',
        );
      }

      final subjectQualified = qualifications
          .where((q) => _int(q['subject_id']) == subjectId)
          .map((q) => _int(q['teacher_id']))
          .toSet();
      if (subjectQualified.isEmpty) {
        add(
          'no_subject_teacher',
          'لا يوجد معلم مؤهل للمادة',
          '$sectionName، مادة $subjectName: لا يوجد معلم مسجل ضمن مؤهلي المادة.',
          'من «البيانات > المعلمون»، سجّل المعلمين المؤهلين للمادة.',
        );
        continue;
      }
      final gradeId = _int(
        section['grade_id'],
        fallback: _int(req['grade_id']),
      );
      if (gradeId <= 0) {
        add(
          'unknown_grade',
          'تعذّر تحديد صف الشعبة',
          'لا يمكن التحقق من صلاحية معلمي مادة $subjectName لأن الصف الفعلي للشعبة غير محدد.',
          'أصلح ارتباط الشعبة بالصف قبل إنشاء التوزيع.',
          category: 'سلامة البيانات',
        );
        continue;
      }
      final allowed = subjectQualified
          .where(
            (teacherId) => policy.isGradeAllowed(teacherId, subjectId, gradeId),
          )
          .toList();
      if (allowed.isEmpty) {
        add(
          'no_teacher_allowed_grade',
          'لا يوجد معلم مسموح له بالمادة والصف',
          '$sectionName، مادة $subjectName: يوجد معلمون مؤهلون للمادة، لكن لا أحد منهم يملك صلاحية تدريسها في هذا الصف.',
          'عدّل صفوف هذه المادة للمعلمين من إدارة البيانات فقط إذا كان ذلك صحيحاً مدرسياً؛ لا يوسّع التطبيق الصلاحيات تلقائياً.',
          category: 'صلاحيات',
        );
        continue;
      }
      final rule = availabilityPolicy.forRequirement(
        requirement: req,
        dayIds: activeDays.map((day) => _int(day['id'])),
        lessonSlotIds: lessonSlots.map((slot) => _int(slot['id'])),
        eligibleTeacherIds: allowed,
        gradeId: gradeId,
      );
      final subjectAllowedSlotCount = lessonSlots
          .where(
            (slot) => !activeSubjectBlocked.contains(
              '$subjectId:${_int(slot['id'])}',
            ),
          )
          .length;
      final configuredSubjectDaily = _int(
        rule.requirement['max_daily_lessons'],
        fallback: 2,
      );
      final explicitRepeat = _int(rule.requirement['allow_same_day']) == 1;
      final necessaryLateRepeat = hasNecessaryLateRepeat(rule.requirement);
      final subjectDailyLimit = explicitRepeat
          ? (configuredSubjectDaily > 0 ? configuredSubjectDaily : 1)
          : (necessaryLateRepeat ? 2 : 1);
      final effectiveSubjectDaily = subjectAllowedSlotCount < subjectDailyLimit
          ? subjectAllowedSlotCount
          : subjectDailyLimit;
      final subjectWeeklyCapacity = activeDayCount * effectiveSubjectDaily;
      if (activeDayCount > 0 && weekly > subjectWeeklyCapacity) {
        final recommendation = !explicitRepeat && weekly > activeDayCount
            ? 'عدد الحصص $weekly أكبر من عدد أيام الدوام $activeDayCount. لكي يوزع التطبيق حصة إضافية دون تغيير بيانات المنهج، يلزم وجود الفترة السادسة فعّالة ومسموحة للمادة، مع فترة عادية أخرى للمادة في اليوم نفسه، وأن يسمح حد الشعبة بالحصة السادسة. تأكد من «البيانات > المدرسة والأوقات» ومن الفترات الممنوعة للمادة. لم يغيّر التطبيق إعداداتك.'
            : 'راجع عدد الحصص وقاعدة تكرار المادة في اليوم والفترات الممنوعة. يجب أن تسمح الإعدادات بسعة أسبوعية لا تقل عن العدد المطلوب؛ لن يغيّر الفاحص القواعد تلقائياً.';
        add(
          'requirement_rule_capacity',
          'عدد حصص المادة يتجاوز قيدها الأسبوعي',
          '$sectionName، مادة $subjectName: المطلوب $weekly حصة أسبوعياً، لكن السعة الحالية تبلغ بحد أقصى $subjectWeeklyCapacity حصة وفق الفترات المتاحة وقاعدة التكرار ($activeDayCount أيام × $effectiveSubjectDaily حصة يومياً).',
          recommendation,
          blocking: true,
          category: 'السعة',
        );
      }

      if (weekly >= 5 && weekly < activeDayCount) {
        final coverageDays = rule.coverageDays;
        if (weekly < coverageDays.length) {
          add(
            'subject_must_cover_every_active_day',
            'عدد الحصص لا يكفي للتغطية اليومية',
            '$sectionName، مادة $subjectName: المطلوب $weekly حصص أسبوعياً لتغطية ${coverageDays.length} أيام يتاح فيها معلم مؤهل.',
            'راجع النصاب الأسبوعي للمادة إذا كان المطلوب تخصيص حصة في كل يوم يتاح فيه معلم مؤهل.',
            blocking: false,
            category: 'توزيع الحصص',
          );
        }
      }
      if (allowed.length == 1) {
        final forcedCount = weekly < subjectWeeklyCapacity
            ? weekly
            : subjectWeeklyCapacity;
        forcedWeeklyDemandByTeacher[allowed.single] =
            (forcedWeeklyDemandByTeacher[allowed.single] ?? 0) + forcedCount;
        forcedTeacherNames[allowed.single] = '${allowed.single}';
      }
      final nonBlockedSlots = lessonSlots
          .where(
            (slot) => !activeSubjectBlocked.contains(
              '$subjectId:${_int(slot['id'])}',
            ),
          )
          .length;
      if (nonBlockedSlots == 0) {
        add(
          'subject_all_slots_blocked',
          'جميع فترات المادة ممنوعة',
          '$sectionName، مادة $subjectName: كل فترات التدريس المتاحة ممنوعة لهذه المادة.',
          'عدّل الفترات الممنوعة للمادة أو أضف فترة مسموحة.',
          category: 'قيود الجدولة',
        );
      }

      // A weekly limit lower than the requested count, or no possible day/slot,
      // is a recoverable issue; the scheduler may still place some lessons.
      final possibleByAvailability = allowed.any(
        (teacherId) => activeDays.any(
          (day) => lessonSlots.any(
            (slot) =>
                availabilityPolicy.isAvailable(
                  teacherId: teacherId,
                  dayId: _int(day['id']),
                  slotId: _int(slot['id']),
                  gradeId: gradeId,
                  subjectId: subjectId,
                ) &&
                !activeSubjectBlocked.contains(
                  '$subjectId:${_int(slot['id'])}',
                ),
          ),
        ),
      );
      if (!possibleByAvailability) {
        add(
          'no_teacher_slot',
          'لا توجد فترة متاحة لمعلمي المادة',
          '$sectionName، مادة $subjectName: المعلمون المسموحون غير متاحين في كل الخانات المتوافقة مع قيود المادة.',
          'راجع إتاحة المعلمين والفترات الممنوعة للمادة.',
          category: 'قيود الجدولة',
        );
      } else {
        // Estimate the maximum usable subject cells after subject blocks and
        // teacher availability. This catches cases where a teacher has one
        // available cell but the requirement asks for many lessons.
        var availableSubjectCapacity = 0;
        for (final day in activeDays) {
          final dayId = _int(day['id']);
          final cells = lessonSlots.where((slot) {
            final slotId = _int(slot['id']);
            if (activeSubjectBlocked.contains('$subjectId:$slotId'))
              return false;
            return allowed.any(
              (teacherId) => availabilityPolicy.isAvailable(
                teacherId: teacherId,
                dayId: dayId,
                slotId: slotId,
                gradeId: gradeId,
                subjectId: subjectId,
              ),
            );
          }).length;
          availableSubjectCapacity += cells < effectiveSubjectDaily
              ? cells
              : effectiveSubjectDaily;
        }
        if (weekly > availableSubjectCapacity) {
          add(
            'subject_availability_capacity',
            'إتاحة المعلمين لا تكفي حصص المادة',
            '$sectionName، مادة $subjectName: المطلوب $weekly حصة، لكن الخانات المتاحة للمعلمين المسموحين بعد احتساب الأيام والفترات المحظورة لا تتجاوز $availableSubjectCapacity حصة.',
            'راجع جدول إتاحة المعلمين، والفترات الممنوعة للمادة، وعدد الحصص الأسبوعية. إذا كانت الإتاحة صحيحة، أضف معلماً مؤهلاً متاحاً أو عدّل المتطلب.',
            category: 'قيود الجدولة',
          );
        }
      }
    }

    for (final item in forcedWeeklyDemandByTeacher.entries) {
      final matchingTeachers = teachers
          .where((row) => _int(row['id']) == item.key)
          .toList();
      if (matchingTeachers.isEmpty) continue;
      final teacher = matchingTeachers.first;
      final limit = _int(teacher['weekly_load']);
      if (limit > 0 && item.value > limit) {
        add(
          'forced_teacher_overload',
          'الطلب الإجباري يتجاوز نصاب معلم',
          'المعلم ${teacher['name'] ?? forcedTeacherNames[item.key] ?? item.key} هو الوحيد المسموح لبعض المتطلبات التي يبلغ مجموعها ${item.value} حصة أسبوعياً، بينما النصاب المسجل له $limit فقط.',
          'وزّع صلاحية المادة والصف على معلم مؤهل بديل، أو صحح النصاب إذا كان مسجلاً خطأً. لا يرفع المحرك النصاب تلقائياً.',
          category: 'نصاب المعلمين',
        );
      }
    }

    // Necessary capacity test for assignments with exactly one eligible
    // teacher. Count DISTINCT usable day/period cells, not a sum of per-subject
    // capacities: a teacher cannot teach two lessons in one cell.
    final forcedRequirements = <int, List<Map<String, Object?>>>{};
    for (final req in requirements) {
      final required = _int(req['weekly_lessons']);
      if (required <= 0) continue;
      final section = sectionById[_int(req['section_id'])];
      final grade = _int(section?['grade_id'], fallback: _int(req['grade_id']));
      if (grade <= 0) continue;
      final subject = _int(req['subject_id']);
      final eligible = qualifications
          .where((q) => _int(q['subject_id']) == subject)
          .map((q) => _int(q['teacher_id']))
          .toSet()
          .where((teacherId) => policy.isGradeAllowed(teacherId, subject, grade))
          .toList();
      if (eligible.length == 1) {
        (forcedRequirements[eligible.single] ??= <Map<String, Object?>>[]).add(req);
      }
    }
    for (final entry in forcedRequirements.entries) {
      final required = entry.value.fold<int>(0,
          (sum, req) => sum + _int(req['weekly_lessons']));
      final usableCells = <String>{};
      for (final req in entry.value) {
        final grade = _int(sectionById[_int(req['section_id'])]?['grade_id'],
            fallback: _int(req['grade_id']));
        for (final day in activeDays) {
          for (final slot in lessonSlots) {
            final dayId = _int(day['id']);
            final slotId = _int(slot['id']);
            if (activeSubjectBlocked.contains('${_int(req['subject_id'])}:$slotId')) continue;
            if (availabilityPolicy.isAvailable(
              teacherId: entry.key, dayId: dayId, slotId: slotId,
              gradeId: grade, subjectId: _int(req['subject_id']),
            )) usableCells.add('$dayId:$slotId');
          }
        }
      }
      if (required > usableCells.length) {
        final teacher = teachers.where((t) => _int(t['id']) == entry.key).firstOrNull;
        final missing = required - usableCells.length;
        add(
          'forced_teacher_availability_capacity',
          'إتاحة معلم إلزامي أقل من حصصه المطلوبة',
          'المعلم ${teacher?['name'] ?? entry.key} يحتاج $required حصص وفق المواد والصفوف التي لا يوجد لها معلم بديل، لكن الشروط تتيح له ${usableCells.length} فترات مختلفة كحد أقصى.',
          'وفّر $missing فترة إضافية مسموحة على الأقل، أو عيّن معلماً آخر مؤهلاً لبعض تلك المواد والصفوف. راجع الإتاحة ونصاب المواد، ولا تُغيَّر شروطك تلقائياً.',
          blocking: true,
          category: 'قيود إتاحة المعلمين',
        );
      }
    }

    // Existing collisions are shown before regeneration, but are not hard stops:
    // a newly generated version may repair an old timetable.
    if (currentEntries.isNotEmpty) {
      final issues = const ConflictDetectionService().scan(
        entries: currentEntries,
        requirements: requirements,
        sections: sections,
        slots: slots,
        teachers: teachers,
        qualifications: qualifications,
        days: days,
        teacherGrades: teacherGrades,
        teacherSubjectGrades: teacherSubjectGrades,
        subjectBlockedSlots: subjectBlockedSlots,
        teacherAvailability: availability,
      );
      // Never hide a blocking issue just because a new issue type was added.
      // Warnings are included separately because these are useful to review
      // before regeneration even though the new distribution may repair them.
      const reviewWarningTypes = <String>{
        'تجاوز النصاب الأسبوعي',
        'تكرار توقيت المادة في أيام متتالية',
        'حصص متتالية زائدة',
        'تعارض المعلم', // warnings here only refer to the sixth-period emergency exception
      };
      final relevant = issues
          .where(
            (issue) =>
                issue.severity == 'خطأ مانع' ||
                reviewWarningTypes.contains(issue.type),
          )
          .toList();
      if (relevant.isNotEmpty) {
        final sample = relevant
            .take(5)
            .map((issue) => '${issue.type}: ${issue.message}')
            .join('\n');
        add(
          'current_timetable_issues',
          'توجد مشكلات في الجدول الحالي',
          'الفحص المسبق وجد ${relevant.length} ملاحظة/تعارضاً في النسخة الحالية. هذه النتائج تخص النسخة الحالية ولا تعني أن التوزيع الجديد سيكررها.\n$sample',
          'يمكن متابعة التوليد لإنشاء نسخة جديدة؛ راجع نتائج التوزيع الجديد قبل حفظه أو اعتماده.',
          category: 'الجدول الحالي',
        );
      }
    }

    return PreflightResult(List<PreflightFinding>.unmodifiable(out));
  }

  static int _int(Object? value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }
}
