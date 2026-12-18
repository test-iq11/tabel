import 'package:iraqi_school_timetable/services/load_report.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iraqi_school_timetable/core/theme.dart';
import 'package:iraqi_school_timetable/features/data_management/blocked_period_grid.dart';
import 'package:iraqi_school_timetable/features/reports/load_report_preview.dart';
import 'package:iraqi_school_timetable/features/timetable/constraint_explanation_dialog.dart';
import 'package:iraqi_school_timetable/features/timetable/distribution_options.dart';
import 'package:iraqi_school_timetable/features/timetable/schedule_dialog.dart';
import 'package:iraqi_school_timetable/services/preflight_inspection_service.dart';
import 'package:iraqi_school_timetable/services/load_report_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final rows = subjectLoadRows(
    sections: [
      {'id': 11, 'grade_name': 'الأول', 'section_name': 'أ'},
      {'id': 12, 'grade_name': 'الأول', 'section_name': 'ب'},
      {'id': 13, 'grade_name': 'الثاني'},
    ],
    subjects: [
      {'id': 1, 'name': 'العلوم'},
      {'id': 2, 'name': 'الرياضيات'},
    ],
    requirements: [
      {'section_id': 11, 'subject_id': 1, 'weekly_lessons': 3},
      {'section_id': 13, 'subject_id': 1, 'weekly_lessons': 5},
      {'section_id': 12, 'subject_id': 2, 'weekly_lessons': 7},
    ],
  );
  test(
    'curriculum preview and export use weekly loads even without placements',
    () async {
      expect(rows, [
        ['المادة', 'الأول / أ', 'الأول / ب', 'الثاني', 'المجموع'],
        ['العلوم', '3', '0', '5', '8'],
        ['الرياضيات', '0', '7', '0', '7'],
        ['المجموع', '3', '7', '5', '15'],
      ]);
      final pdf = await const LoadReportPdf().build(
        schoolName: 'مدرسة الاختبار',
        rows: rows,
      );
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    },
  );
  test('long portrait report paginates sections and materials', () async {
    final wide = subjectLoadRows(
      sections: [
        for (int i = 1; i <= 12; i++)
          {'id': i, 'grade_name': 'الأول', 'section_name': 'شعبة $i'},
      ],
      subjects: [
        for (int i = 1; i <= 27; i++) {'id': i, 'name': 'مادة $i'},
      ],
      requirements: [
        {'section_id': 12, 'subject_id': 27, 'weekly_lessons': 5},
      ],
    );
    expect(wide.last.last, '5');
    final pdf = await const LoadReportPdf().build(
      schoolName: 'مدرسة الاختبار',
      rows: wide,
      pageFormat: PdfPageFormat.a4,
    );
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(pdf)).length,
      4,
    );
  });

  test(
    'weekly loads and requirements keep deficits and overages separate',
    () async {
      final teachers = teacherLoadRows([
        {
          'teacher_name': 'سارة',
          'target_load': 20,
          'assigned_lessons': 17,
          'remaining': 3,
          'days_with_lessons': 4,
          'gaps': 2,
        },
        {
          'teacher_name': 'أحمد',
          'target_load': 18,
          'assigned_lessons': 20,
          'overload': 2,
          'days_with_lessons': 5,
          'gaps': 1,
        },
      ]);
      expect(teachers.last, ['المجموع', '38', '37', '3', '2', '–', '3']);
      final requirements = requirementRows(
        [
          {
            'section_id': 1,
            'subject_id': 1,
            'weekly_lessons': 1,
            'grade_name': 'الأول',
            'subject_name': 'العلوم',
          },
          {
            'section_id': 2,
            'subject_id': 1,
            'weekly_lessons': 3,
            'grade_name': 'الثاني',
            'subject_name': 'العلوم',
          },
        ],
        [
          for (int i = 0; i < 2; i++) {'section_id': 1, 'subject_id': 1},
        ],
      );
      expect(requirements.last, ['المجموع', '', '', '4', '2', '3']);
      for (final item in [
        (teachers, LoadReportKind.teachers),
        (requirements, LoadReportKind.requirements),
      ]) {
        final bytes = await const LoadReportPdf().build(
          kind: item.$2,
          rows: item.$1,
          schoolName: 'مدرستي',
        );
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      }
    },
  );

  for (final dark in [true, false]) {
    testWidgets('narrow RTL controls and dialogs, dark=$dark', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late BuildContext page;
      int? toggled;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(dark: dark),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(dark ? 1.35 : 1)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                page = context;
                return ListView(
                  children: [
                    BlockedPeriodGrid(
                      subjectId: 1,
                      slots: [
                        for (int n = 1; n <= 7; n++)
                          {'id': n, 'name': 'الحصة $n'},
                      ],
                      blocked: {1},
                      pending: {},
                      onChanged: (slot, blocked) {
                        if (blocked) toggled = slot['id'] as int;
                      },
                    ),
                    LoadReportPreview(rows: rows),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('block-1-2')));
      expect(toggled, 2);
      await tester.ensureVisible(find.byType(LoadReportPreview));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      showConstraintExplanations(page, [], input: {});
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(
              find
                  .descendant(
                    of: find.byType(Dialog),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .height,
        lessThan(568),
      );
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      showDistributionOptions(page, deep: true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      final decision = showDialog<bool>(
        context: page,
        builder: (context) => PreflightDialog(
          result: PreflightResult(
            List.filled(
              25,
              const PreflightFinding(
                code: 'note',
                title: 'ملاحظة',
                message: 'للمراجعة\nتفاصيل',
                recommendation: 'راجع الحصص',
              ),
            ),
          ),
          allowContinue: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('متابعة إلى التوزيع'));
      await tester.pumpAndSettle();
      expect(await decision, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
