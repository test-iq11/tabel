import '../data_management/data_management_page.dart' show editSubjectData;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../data/database_service.dart';
import '../../core/glyphs.dart';
import '../../core/studio_cards.dart';

String normalizeSmartText(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'\s+'), ' ');

class SmartAccessTarget {
  const SmartAccessTarget(
    this.label,
    this.description,
    this.route, {
    this.teacherId,
    this.sectionId,
    this.subject,
  });
  final String label, description;
  final int route;
  final int? teacherId, sectionId;
  final Map<String, Object?>? subject;
  String get category => subject != null
      ? 'المواد'
      : teacherId != null
      ? 'المعلمون'
      : sectionId != null
      ? 'الصفوف'
      : 'الأقسام والأدوات';
}

Future<void> showSmartAccess(
  BuildContext context, {
  required ValueChanged<int> onNavigate,
  ValueChanged<int>? onTeacher,
  ValueChanged<int>? onSection,
  VoidCallback? onSubjectSaved,
}) async {
  final target = await showModalBottomSheet<SmartAccessTarget>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    barrierColor: const Color(0x70212947),
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
      child: const _SearchDialog(),
    ),
  );
  if (target == null || !context.mounted) return;
  if (target.subject != null) {
    await editSubjectData(
      context,
      target.subject,
      onSubjectSaved ?? () {},
      () => onNavigate(7),
    );
    return;
  }
  if (target.teacherId != null && onTeacher != null) {
    onTeacher(target.teacherId!);
  } else if (target.sectionId != null && onSection != null) {
    onSection(target.sectionId!);
  } else {
    onNavigate(target.route);
  }
}

class _SearchDialog extends StatefulWidget {
  const _SearchDialog();
  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _query = TextEditingController();
  late final Future<List<SmartAccessTarget>> _future = _load();
  Future<List<SmartAccessTarget>> _load() async {
    final db = DatabaseService.instance;
    return [
      for (final e in await db.rows('teachers', orderBy: 'name'))
        SmartAccessTarget(
          '${e['name']}',
          'جدول المعلم',
          1,
          teacherId: e['id'] as int,
        ),
      for (final e in await db.sectionsDetailed())
        SmartAccessTarget(
          '${e['grade_name']} ${e['section_name'] ?? e['name']}',
          'جدول الصف',
          1,
          sectionId: e['id'] as int,
        ),
      for (final e in await db.rows('subjects', orderBy: 'name'))
        SmartAccessTarget('${e['name']}', 'قيود المادة', 4, subject: e),
      const SmartAccessTarget('إتاحة المعلمين', 'ساعات الدوام ومنع الحصص', 5),
      const SmartAccessTarget('المعلمون', 'المؤهلات والأنصبة', 2),
      const SmartAccessTarget('فحص التعارضات', 'مراجعة القيود', 6),
      const SmartAccessTarget('النسخ والاعتماد', 'إصدارات الجدول', 9),
      const SmartAccessTarget('الصفوف والشعب', 'إدارة الصفوف', 17),
      const SmartAccessTarget('الحصص المطلوبة', 'أعداد المواد لكل صف', 3),
      const SmartAccessTarget('التقارير', 'معاينة وحفظ وطباعة', 10),
      const SmartAccessTarget('النسخ الاحتياطية', 'حفظ واستعادة البيانات', 11),
      const SmartAccessTarget('توزيع الحصص', 'توزيع محلي دون إنترنت', 7),
      const SmartAccessTarget('طوارئ اليوم والغياب', 'إعداد خطة بدلاء', 8),
      const SmartAccessTarget('إعدادات التطبيق', 'الخط والوضع الليلي', 15),
      const SmartAccessTarget('ماذا لو؟', 'مختبر السيناريوهات', 16),
    ];
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        390;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'البحث في جدولي',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Glyphs.x, size: 17),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('smart-access-query'),
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'ابحث عن معلم، صف، مادة أو أداة',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Glyphs.search,
                    color: scheme.primary,
                    size: 20,
                  ),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Glyphs.x, size: 18),
                          tooltip: 'مسح',
                          onPressed: () => setState(_query.clear),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              if (_query.text.trim().isEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'وصول سريع',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (context, bounds) => Wrap(
                            spacing: 9,
                            runSpacing: 9,
                            children: [
                              for (final (id, title, icon, tone) in const [
                                (
                                  5,
                                  'إتاحة المعلمين',
                                  Glyphs.calendarCheck2,
                                  StudioTone.teal,
                                ),
                                (
                                  7,
                                  'توزيع الجدول',
                                  Glyphs.wandSparkles,
                                  StudioTone.lavender,
                                ),
                                (
                                  2,
                                  'المعلمون',
                                  Glyphs.usersRound,
                                  StudioTone.blue,
                                ),
                                (
                                  16,
                                  'مختبر ماذا لو؟',
                                  Glyphs.flaskConical,
                                  StudioTone.rose,
                                ),
                                (
                                  9,
                                  'النسخ والاعتماد',
                                  Glyphs.folderClock,
                                  StudioTone.blue,
                                ),
                                (
                                  11,
                                  'النسخ الاحتياطية',
                                  Glyphs.databaseBackup,
                                  StudioTone.teal,
                                ),
                              ])
                                SizedBox(
                                  width: (bounds.maxWidth - 18) / 3,
                                  height: compact ? 70 : 92,
                                  child: Material(
                                    color: scheme.surfaceContainerLow,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(
                                        color: scheme.outlineVariant,
                                      ),
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(18),
                                      onTap: () => Navigator.pop(
                                        context,
                                        SmartAccessTarget(title, '', id),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            StudioIcon(
                                              icon,
                                              tone: tone,
                                              size: compact ? 28 : 38,
                                            ),
                                            const SizedBox(height: 5),
                                            Flexible(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  title,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Flexible(
                  child: SizedBox(
                    height: 320,
                    child: FutureBuilder<List<SmartAccessTarget>>(
                      future: _future,
                      builder: (context, snapshot) {
                        if (snapshot.hasError)
                          return const Center(
                            child: Text('تعذر تحميل البحث. أعد المحاولة.'),
                          );
                        if (!snapshot.hasData)
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        final query = normalizeSmartText(_query.text);
                        final items = snapshot.data!
                            .where(
                              (e) => normalizeSmartText(
                                '${e.label} ${e.description}',
                              ).contains(query),
                            )
                            .toList();
                        if (items.isEmpty)
                          return const Center(
                            child: Text('لا توجد نتائج. جرّب اسماً آخر.'),
                          );
                        return ListView(
                          children: [
                            for (final category in [
                              'الأقسام والأدوات',
                              'المعلمون',
                              'الصفوف',
                              'المواد',
                            ])
                              if (items.any((e) => e.category == category)) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    '$category  ·  ${items.where((e) => e.category == category).length}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                for (final item in items.where(
                                  (e) => e.category == category,
                                ))
                                  ListTile(
                                    leading: Icon(
                                      item.subject == null
                                          ? Icons.arrow_circle_left_outlined
                                          : Icons.menu_book_outlined,
                                    ),
                                    title: Text(item.label),
                                    subtitle: Text(item.description),
                                    trailing: const Icon(Icons.chevron_left),
                                    onTap: () => Navigator.pop(context, item),
                                  ),
                              ],
                          ],
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
