import 'package:flutter/material.dart';

import '../../data/database_service.dart';
import '../../core/glyphs.dart';
import '../../services/conflict_detection_service.dart';

/// One actionable, data-backed in-app notice. This is NOT an Android push
/// notification: the bell checks the saved school data each time it is opened.
class JadwaliNotice {
  const JadwaliNotice({
    required this.title,
    required this.message,
    required this.destination,
    required this.icon,
    required this.severity,
  });

  final String title;
  final String message;
  final int destination;
  final IconData icon;
  final String severity;
}

class JadwaliNotificationData {
  const JadwaliNotificationData(this.items, this.blockers, this.warnings);

  final List<JadwaliNotice> items;
  final int blockers;
  final int warnings;

  /// The status is derived entirely from the saved school summary and the
  /// same conflict detector used by the Conflicts screen.
  static JadwaliNotificationData fromCurrentStatus({
    required Map<String, Object?> summary,
    required bool hasActiveTimetable,
    required List<ConflictIssue> issues,
  }) {
    final items = <JadwaliNotice>[];
    final requiredLessons = (summary['الحصص المطلوبة'] as num?)?.toInt() ?? 0;
    final unplaced = (summary['الحصص المتبقية'] as num?)?.toInt() ?? 0;
    if (requiredLessons <= 0) {
      items.add(
        const JadwaliNotice(
          title: 'الحصص المطلوبة غير مكتملة',
          message: 'أدخل عدد حصص المواد لكل صف من إعداد الجدول.',
          destination: 13,
          icon: Icons.school_outlined,
          severity: 'تهيئة',
        ),
      );
    } else if (!hasActiveTimetable) {
      items.add(
        const JadwaliNotice(
          title: 'لم يُنشأ جدول معتمد بعد',
          message: 'افتح التوزيع والحلول لإنشاء جدول ومراجعته.',
          destination: 7,
          icon: Icons.calendar_month_outlined,
          severity: 'تنبيه',
        ),
      );
    } else if (unplaced > 0) {
      items.add(
        JadwaliNotice(
          title: '$unplaced حصة لم تُوزع بعد',
          message: 'من أصل $requiredLessons حصة مطلوبة. راجع التوزيع والقيود.',
          destination: 7,
          icon: Icons.event_busy_outlined,
          severity: 'تنبيه',
        ),
      );
    }

    final blockers = issues.where((i) => i.severity == 'خطأ مانع').toList();
    final warnings = issues.where((i) => i.severity == 'تحذير').toList();
    // A short digest, not a fictitious issue count. Full details remain in
    // the dedicated conflict screen. The list is freshly generated on open.
    for (final issue in blockers.take(4)) {
      items.add(
        JadwaliNotice(
          title: issue.type,
          message: issue.message,
          destination: 6,
          icon: Icons.error_outline,
          severity: 'خطأ مانع',
        ),
      );
    }
    for (final issue in warnings.take(3)) {
      items.add(
        JadwaliNotice(
          title: issue.type,
          message: issue.message,
          destination: 6,
          icon: Icons.warning_amber_outlined,
          severity: 'تحذير',
        ),
      );
    }
    if (items.isEmpty) {
      items.add(
        JadwaliNotice(
          title: hasActiveTimetable
              ? 'لا توجد تنبيهات حرجة في الفحص الحالي'
              : 'البيانات تحتاج إلى الإعداد',
          message: hasActiveTimetable
              ? 'آخر فحص لم يرصد تعارضات مانعة أو حصصًا ناقصة. يمكنك فتح فحص التعارضات للمراجعة التفصيلية.'
              : 'أكمل بيانات المدرسة والحصص المطلوبة أولًا.',
          destination: hasActiveTimetable ? 6 : 13,
          icon: Icons.check_circle_outline,
          severity: 'معلومة',
        ),
      );
    }
    return JadwaliNotificationData(items, blockers.length, warnings.length);
  }
}

class JadwaliNotificationRepository {
  const JadwaliNotificationRepository();

  Future<JadwaliNotificationData> load() async {
    final db = DatabaseService.instance;
    final summary = await db.summary();
    final yearId = await db.activeYearId();
    final versionId = await db.activeVersionId(yearId);
    if (versionId == null) {
      return JadwaliNotificationData.fromCurrentStatus(
        summary: summary,
        hasActiveTimetable: false,
        issues: const [],
      );
    }
    final issues = const ConflictDetectionService().scan(
      entries: await db.entriesDetailed(versionId: versionId),
      sections: await db.sectionsDetailed(),
      requirements: await db.requirementsDetailed(),
      slots: await db.rows('time_slots'),
      teachers: await db.rows('teachers'),
      qualifications: await db.rows('teacher_subjects'),
      days: await db.rows('school_days'),
      teacherGrades: await db.rows('teacher_grades'),
      teacherSubjectGrades: await db.rows('teacher_subject_grades'),
      subjectBlockedSlots: await db.rows('subject_blocked_slots'),
      teacherAvailability: await db.rows('teacher_availability'),
    );
    return JadwaliNotificationData.fromCurrentStatus(
      summary: summary,
      hasActiveTimetable: true,
      issues: issues,
    );
  }
}

/// Live in-app notices, separate from system notifications.
class JadwaliNotificationPanel extends StatefulWidget {
  const JadwaliNotificationPanel({
    required this.onNavigate,
    this.readNotices,
    this.repository = const JadwaliNotificationRepository(),
    super.key,
  });

  final ValueChanged<int> onNavigate;
  final Set<String>? readNotices;
  final JadwaliNotificationRepository repository;

  @override
  State<JadwaliNotificationPanel> createState() =>
      _JadwaliNotificationPanelState();
}

class _JadwaliNotificationPanelState extends State<JadwaliNotificationPanel> {
  late Future<JadwaliNotificationData> _result;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _result = widget.repository.load();

  void _go(int destination) {
    Navigator.of(context).pop();
    widget.onNavigate(destination);
  }

  Color _tone(ColorScheme scheme, String severity) => switch (severity) {
    'خطأ مانع' => scheme.error,
    'تحذير' || 'تنبيه' => const Color(0xffb9782c),
    'تهيئة' => scheme.primary,
    _ => const Color(0xff168d7c),
  };

  late final _read = widget.readNotices ?? <String>{};
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'تنبيهات جدولي',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'تحديث التنبيهات',
                onPressed: () => setState(_refresh),
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FutureBuilder<JadwaliNotificationData>(
            future: _result,
            builder: (context, snap) {
              if (snap.hasError)
                return Text('تعذّر فحص التنبيهات: ${snap.error}');
              if (!snap.hasData)
                return const Center(child: CircularProgressIndicator());
              final result = snap.data!;
              final items = [
                ...result.items,
                if (!result.items.any((i) => i.destination == 9))
                  const JadwaliNotice(
                    title: 'النسخ والاعتماد',
                    message: 'راجع حالة اعتماد الجدول النشط',
                    destination: 9,
                    icon: Glyphs.clipboardCheck,
                    severity: 'تهيئة',
                  ),
                const JadwaliNotice(
                  title: 'النسخ الاحتياطية',
                  message: 'احفظ نسخة من بيانات المدرسة',
                  destination: 11,
                  icon: Glyphs.databaseBackup,
                  severity: 'نسخة',
                ),
              ];
              String id(JadwaliNotice n) =>
                  '${n.destination}/${n.title}/${n.message}';
              final anyUnread = items.any((n) => !_read.contains(id(n)));
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    key: const ValueKey('live-notification-list'),
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: scheme.primary,
                            child: Icon(
                              Glyphs.bellDot,
                              color: scheme.onPrimary,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              anyUnread ? 'تنبيهات جديدة' : 'التنبيهات السابقة',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Flexible(
                            child: !anyUnread
                                ? const Text(
                                    "✓ الكل مقروء",
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xff168d7c),
                                    ),
                                  )
                                : TextButton(
                                    onPressed: anyUnread
                                        ? () => setState(
                                            () => _read.addAll(items.map(id)),
                                          )
                                        : null,
                                    child: const Text(
                                      'تحديد الكل كمقروء',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                      for (final item in items) ...[
                        const Divider(height: 17),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          horizontalTitleGap: 11,
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: _tone(
                                scheme,
                                item.severity,
                              ).withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              item.icon,
                              color: _tone(scheme, item.severity),
                              size: 20,
                            ),
                          ),
                          title: Text(
                            item.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: Text(
                            item.message,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_read.contains(id(item)))
                                CircleAvatar(
                                  radius: 4,
                                  backgroundColor: scheme.primary,
                                ),
                              const SizedBox(width: 10),
                              const Icon(Glyphs.chevronLeft, size: 15),
                            ],
                          ),
                          onTap: () {
                            _read.add(id(item));
                            _go(item.destination);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
