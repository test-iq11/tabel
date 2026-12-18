import 'dart:io';

import 'package:iraqi_school_timetable/features/dashboard/dashboard_page.dart';
import 'package:iraqi_school_timetable/features/data_management/availability_page.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iraqi_school_timetable/core/interface_settings.dart';
import 'package:iraqi_school_timetable/data/database_service.dart';
import 'package:iraqi_school_timetable/features/data_management/data_management_page.dart';
import 'package:iraqi_school_timetable/features/setup/grade_daily_lessons_page.dart';
import 'package:iraqi_school_timetable/features/smart/smart_access_dialog.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final storage = DatabaseService.instance;
  late Directory dir;
  late PathProviderPlatform paths;
  late int teacher, subject, grade;
  late Map<String, Object?> person;
  late List<Map<String, Object?>> materials;
  setUpAll(() async {
    paths = PathProviderPlatform.instance;
    dir = await Directory.systemTemp.createTemp('preview-editor-');
    PathProviderPlatform.instance = _Paths(dir.path);
    final db = await storage.database;
    grade = (await db.query('grades')).first['id'] as int;
    materials = await db.query('subjects');
    subject = materials.first['id'] as int;
    teacher = await db.insert('teachers', {
      'name': 'اختبار المعلم',
      'weekly_load': 14,
      'max_daily_lessons': 6,
      'max_consecutive_lessons': 4,
      'code': 'AB',
    });
    person = (await db.query(
      'teachers',
      where: 'id=?',
      whereArgs: [teacher],
    )).first;
    await db.insert('teacher_subjects', {
      'teacher_id': teacher,
      'subject_id': subject,
    });
    await db.insert('teacher_subject_grades', {
      'teacher_id': teacher,
      'subject_id': subject,
      'grade_id': grade,
    });
  });
  tearDownAll(() async {
    await storage.close();
    PathProviderPlatform.instance = paths;
    await dir.delete(recursive: true);
  });
  Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ready(), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> render(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (ctx, w) => Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
        ),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets(
    'Teacher editor occupies the phone width and folding a subject preserves its grants',
    (tester) async {
      var saved = false;
      await render(
        tester,
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => editTeacherData(ctx, materials, person, () {
              saved = true;
            }),
            child: const Text('تعديل'),
          ),
        ),
      );
      await tester.tap(find.text('تعديل'));
      final sheet = find.byKey(const ValueKey('editor-sheet'));
      await pumpUntil(tester, () => sheet.evaluate().isNotEmpty);
      expect(tester.getRect(sheet).width, 360);
      expect(tester.getRect(sheet).bottom, 820);
      expect(find.text('النصاب الأسبوعي'), findsOneWidget);
      final button = find.byKey(ValueKey('teacher-subject-$subject'));
      final choice = find.byKey(ValueKey('grade-$subject-$grade'));
      expect(choice, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(choice, findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(of: choice, matching: find.byType(Checkbox)),
            )
            .value,
        isTrue,
      );
      final save = find.text('حفظ المعلم');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await pumpUntil(tester, () => saved);
      await tester.runAsync(() async {
        final db = await storage.database;
        final rows = await db.query(
          'teacher_subject_grades',
          where: 'teacher_id=?',
          whereArgs: [teacher],
        );
        expect(rows.single['grade_id'], grade);
        expect(rows.single['subject_id'], subject);
        expect(
          (await db.query(
            'teachers',
            where: 'id=?',
            whereArgs: [teacher],
          )).single['code'],
          'AB',
        );
      });
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Subject result opens editor with selected material and respects cancellation',
    (tester) async {
      await render(
        tester,
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showSmartAccess(
              ctx,
              onNavigate: (_) => fail('unexpected navigation'),
            ),
            child: const Text('بحث'),
          ),
        ),
        scale: 1.3,
      );
      await tester.tap(find.text('بحث'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('smart-access-query')),
        materials.first['name'] as String,
      );
      await pumpUntil(
        tester,
        () => find.text('قيود المادة').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('قيود المادة').first);
      await pumpUntil(
        tester,
        () => find.text('تعديل المادة وقيودها').evaluate().isNotEmpty,
      );
      expect(find.text('اللون'), findsOneWidget);
      expect(find.text(materials.first['name'] as String), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق').last);
      await tester.pumpAndSettle();
      expect(find.text('تعديل المادة وقيودها'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Daily matrix accepts Arabic numerals inline', (tester) async {
    await render(
      tester,
      GradeDailyLessonsPage(onChanged: () {}, onSchoolTimes: () {}),
    );
    await pumpUntil(
      tester,
      () => find.byType(TextFormField).evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(TextFormField).first, '٥');
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      '5',
    );
    expect(tester.takeException(), isNull);
  });
  test('One shortcut survives a restart', () async {
    SharedPreferences.setMockInitialValues({
      'ui_shortcuts': ['16'],
    });
    final settings = InterfaceSettings();
    await settings.load();
    expect(settings.shortcuts, [16]);
    settings.dispose();
  });

  testWidgets(
    'Teacher shortcut in availability opens the chosen teacher at large text',
    (tester) async {
      await render(
        tester,
        AvailabilityPage(
          teacher: teacher,
          onChanged: () {},
          onEditTeachers: () => fail('opened the whole list'),
        ),
        scale: 1.4,
      );
      final shortcut = find.text('تعديل اختصاصات المعلم');
      await pumpUntil(
        tester,
        () =>
            find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            find.byType(ListView).evaluate().isNotEmpty,
      );
      if (shortcut.evaluate().isEmpty) {
        final scroll = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(shortcut, 240, scrollable: scroll);
      }
      await tester.ensureVisible(shortcut);
      await tester.pumpAndSettle();
      await tester.tap(shortcut);
      await pumpUntil(
        tester,
        () => find.text('تعديل بيانات المعلم').evaluate().isNotEmpty,
      );
      expect(find.text('اختبار المعلم'), findsWidgets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const ValueKey('editor-sheet'))).bottom,
        520,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('إغلاق').last);
      await tester.pumpAndSettle();
    },
  );
  testWidgets('Grade and its first section save in one transaction', (
    tester,
  ) async {
    var changed = false;
    await render(
      tester,
      GradesSectionsPage(
        onChanged: () {
          changed = true;
        },
      ),
    );
    await pumpUntil(tester, () => find.text('إضافة صف').evaluate().isNotEmpty);
    await tester.tap(find.text('إضافة صف'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'تجربة الصف');
    await tester.enterText(find.byType(TextField).last, 'ب');
    await tester.tap(find.text('حفظ'));
    await pumpUntil(
      tester,
      () =>
          changed &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.text('إضافة صف').evaluate().isNotEmpty,
    );
    await tester.runAsync(() async {
      final result = await storage.sectionsDetailed();
      expect(
        result.singleWhere(
          (s) => s['grade_name'] == 'تجربة الصف',
        )['section_name'],
        'ب',
      );
    });
    expect(tester.takeException(), isNull);
  });
  testWidgets('Weekly picker moves from a holiday to the chosen working day', (
    tester,
  ) async {
    await render(
      tester,
      DashboardPage(onNavigate: (_) {}, now: () => DateTime(2026, 12, 11)),
    );
    final picker = find.byKey(const ValueKey('home-date-picker'));
    await pumpUntil(tester, () => picker.evaluate().isNotEmpty);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.text('اختيار اليوم'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-weekday-7')));
    await tester.pumpAndSettle();
    expect(find.text('جدول الأحد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
