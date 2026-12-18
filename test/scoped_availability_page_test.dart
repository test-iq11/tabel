import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:iraqi_school_timetable/data/database_service.dart';
import 'package:iraqi_school_timetable/features/data_management/availability_page.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.directory);
  final String directory;
  @override
  Future<String> getApplicationSupportPath() async => directory;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late int teacherId, subjectId;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp(
      'jadwali-availability-ui-',
    );
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    final db = await DatabaseService.instance.database;
    teacherId = await db.insert('teachers', {'name': 'معلم الإتاحة'});
    subjectId = await db.insert('subjects', {'name': 'مادة الاختبار'});
    await db.insert('teacher_subjects', {
      'teacher_id': teacherId,
      'subject_id': subjectId,
    });
  });
  tearDownAll(() async {
    await DatabaseService.instance.close();
    PathProviderPlatform.instance = oldPaths;
    await directory.delete(recursive: true);
  });
  Future<void> settle(WidgetTester tester, {Finder? until}) async {
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (i >= 4 &&
          (until == null || until.evaluate().isNotEmpty) &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          find
              .byKey(const ValueKey('availability-cell:1:1'))
              .evaluate()
              .isNotEmpty &&
          tester
                  .widget<FilledButton>(
                    find.byKey(const ValueKey('availability-cell:1:1')),
                  )
                  .onPressed !=
              null)
        break;
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    if (until != null) expect(until, findsOneWidget);
  }

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'scope selection saves grade and subject without replacing a general ban at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          final db = await DatabaseService.instance.database;
          await db.delete('teacher_availability');
          await db.insert('teacher_availability', {
            'teacher_id': teacherId,
            'day_id': 1,
            'slot_id': 2,
            'is_available': 0,
          });
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: AvailabilityPage(onChanged: () {}, onEditTeachers: () {}),
            ),
          ),
        );
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('availability-grade:0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('الأول').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('availability-subject:0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مادة الاختبار').last);
        await tester.pumpAndSettle();
        final cell = find.byKey(const ValueKey('availability-cell:1:1'));
        await tester.ensureVisible(cell);
        await tester.pumpAndSettle();
        await tester.tap(cell);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('availability-block-selected')),
        );
        await settle(tester);
        final saved = await tester.runAsync(
          () async => (await DatabaseService.instance.database).query(
            'teacher_availability',
          ),
        );
        expect(saved, hasLength(2));
        final scope = saved!.singleWhere((r) => r['slot_id'] == 1);
        expect(scope['grade_id'], 1);
        expect(scope['subject_id'], subjectId);
        expect(saved.singleWhere((r) => r['slot_id'] == 2)['grade_id'], isNull);
        final inheritedCell = tester.widget<FilledButton>(
          find.byKey(const ValueKey('availability-cell:1:2')),
        );
        expect(inheritedCell.onPressed, isNull);
        await tester.tap(cell);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('availability-clear-selected')),
        );
        await settle(tester);
        final remaining = await tester.runAsync(
          () async => (await DatabaseService.instance.database).query(
            'teacher_availability',
          ),
        );
        expect(remaining, hasLength(1));
        expect(remaining!.single['slot_id'], 2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('bulk removal clears general and scoped teacher bans only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final explicitAvailability = {
      'teacher_id': teacherId,
      'day_id': 1,
      'slot_id': 1,
      'is_available': 1,
      'grade_id': null,
      'subject_id': null,
    };
    final subjectRestriction = {'subject_id': subjectId, 'slot_id': 2};
    await tester.runAsync(() async {
      final db = await DatabaseService.instance.database;
      await db.delete('teacher_availability');
      final otherTeacher = await db.insert('teachers', {'name': 'معلم ثانٍ'});
      await db.insert('teacher_availability', explicitAvailability);
      await db.insert('teacher_availability', {
        ...explicitAvailability,
        'slot_id': 2,
        'is_available': 0,
      });
      await db.insert('teacher_availability', {
        ...explicitAvailability,
        'teacher_id': otherTeacher,
        'day_id': 2,
        'is_available': 0,
        'grade_id': 1,
        'subject_id': subjectId,
      });
      await db.insert('subject_blocked_slots', subjectRestriction);
    });
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: AvailabilityPage(
            onChanged: () => changes++,
            onEditTeachers: () {},
          ),
        ),
      ),
    );
    await settle(tester);
    final clear = find.byKey(const ValueKey('clear-availability-restrictions'));
    final storage = DatabaseService.instance;
    await tester.scrollUntilVisible(
      clear,
      190,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(changes, 0);
    expect(
      await tester.runAsync(() => storage.rows('teacher_availability')),
      hasLength(3),
    );

    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await settle(tester, until: find.byType(SnackBar));
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).content,
      isA<Text>().having(
        (text) => text.data,
        'message',
        'أُزيلت جميع قيود الإتاحة.',
      ),
    );
    expect(changes, 1);
    expect(tester.widget<OutlinedButton>(clear).onPressed, isNull);
    expect(await tester.runAsync(() => storage.rows('teacher_availability')), [
      explicitAvailability,
    ]);
    expect(await tester.runAsync(() => storage.rows('subject_blocked_slots')), [
      subjectRestriction,
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'selects cells directly and edits an active-period column without the weekly shortcut',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final storage = DatabaseService.instance;
      const sixth = 6;
      final broaderRule = {
        'teacher_id': teacherId,
        'day_id': 1,
        'slot_id': sixth,
        'is_available': 0,
        'grade_id': null,
        'subject_id': null,
      };
      final otherTeacher = await tester.runAsync(() async {
        final db = await storage.database;
        await db.delete('teacher_availability');
        await db.update('school_days', {'is_active': 0}, where: 'id=5');
        final id = await db.insert('teachers', {'name': 'ياسين'});
        await db.insert('teacher_availability', broaderRule);
        await db.insert('teacher_availability', {
          ...broaderRule,
          'teacher_id': id,
        });
        return id;
      });
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AvailabilityPage(
              onChanged: () => changes++,
              onEditTeachers: () {},
            ),
          ),
        ),
      );
      await settle(tester);

      Future<void> tapKey(String key, {bool saves = false}) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        if (saves) {
          await settle(tester);
        } else {
          await tester.pumpAndSettle();
        }
      }

      Future<List<Map<String, Object?>>> rules() async =>
          (await tester.runAsync(() => storage.rows('teacher_availability')))!;

      await tapKey('availability-grade:0');
      await tester.tap(find.text('الأول').last);
      await tester.pumpAndSettle();
      await tapKey('availability-subject:0');
      await tester.tap(find.text('مادة الاختبار').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('availability-weekly-block')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('availability-multi-select')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('availability-block-selected')),
        findsNothing,
      );
      final column = find.byKey(const ValueKey('availability-column-٦'));
      await tester.ensureVisible(column);
      await tester.pumpAndSettle();
      await tester.tap(column);
      await tester.pumpAndSettle();
      expect(find.text('3 فترة محددة'), findsOneWidget);
      expect((await rules()).length, 2);
      await tapKey('availability-block-selected', saves: true);
      final weekly = (await rules())
          .where((row) => row['grade_id'] == 1)
          .toList();
      expect(weekly.map((row) => row['day_id']), unorderedEquals([2, 3, 4]));
      expect(
        weekly.every(
          (row) =>
              row['teacher_id'] == teacherId &&
              row['subject_id'] == subjectId &&
              row['slot_id'] == sixth,
        ),
        isTrue,
      );
      expect(changes, 1);

      await tapKey('availability-cell:1:1');
      expect(find.text('1 فترة محددة'), findsOneWidget);
      await tapKey('availability-cell:1:1');
      expect(
        find.byKey(const ValueKey('availability-block-selected')),
        findsNothing,
      );
      await tapKey('availability-cell:1:1');
      await tapKey('availability-cell:2:2');
      expect(find.text('2 فترة محددة'), findsOneWidget);
      expect((await rules()).length, 5);
      await tapKey('availability-block-selected', saves: true);
      expect(changes, 2);
      expect((await rules()).length, 7);

      await tester.ensureVisible(column);
      await tester.pumpAndSettle();
      await tester.tap(column);
      await tester.pumpAndSettle();
      expect(find.text('3 فترة محددة'), findsOneWidget);
      await tapKey('availability-clear-selected', saves: true);
      expect(changes, 3);
      final remaining = await rules();
      expect(
        remaining,
        containsAll([
          broaderRule,
          {...broaderRule, 'teacher_id': otherTeacher},
        ]),
      );
      expect(
        remaining
            .where((row) => row['grade_id'] == 1)
            .map((row) => row['slot_id']),
        unorderedEquals([1, 2]),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
