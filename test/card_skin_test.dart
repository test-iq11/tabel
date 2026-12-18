import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iraqi_school_timetable/core/interface_settings.dart';
import 'package:iraqi_school_timetable/core/design_widgets.dart';
import 'package:iraqi_school_timetable/core/studio_cards.dart';
import 'package:iraqi_school_timetable/core/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('old styles are discarded without affecting custom ordering', () async {
    SharedPreferences.setMockInitialValues({
      'ui_card_skin': 7,
      'ui_card_shape': 'circle',
      'ui_card_shapes': ['setup-5=square'],
      'ui_setup_card_order': ['5', '7'],
    });
    final ui = InterfaceSettings.instance;
    await ui.load();
    await ui.save();
    await ui.load();
    expect(ui.setupCardOrder, [5, 7]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.startsWith('ui_card_')), isEmpty);
  });
  testWidgets('card sizes are actionable in narrow layout and both modes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var taps = 0;
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 136,
                child: ActionTile(
                  title: 'الصفوف والشعب',
                  subtitle: 'إدارة الصفوف والشعب',
                  icon: Icons.school_outlined,
                  onTap: () => taps++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ActionTile));
      await tester.pumpAndSettle();
    }
    expect(taps, 2);
  });

  testWidgets('cards keep a lighter surface and readable labels', (
    tester,
  ) async {
    const glass = ValueKey('glass-card');
    const label = 'إعداد الجدول';
    for (final dark in [false, true]) {
      final theme = buildAppTheme(dark: dark);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Center(
              child: StudioCard(
                key: glass,
                tone: StudioTone.teal,
                child: Text(label),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final decorated = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(glass),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final fill = (decorated.decoration as BoxDecoration).color!;
      final ink = DefaultTextStyle.of(tester.element(find.text(label)))
          .style
          .color!;
      final fillLuminance = fill.computeLuminance();
      final inkLuminance = ink.computeLuminance();
      if (dark) {
        expect(
          fillLuminance,
          greaterThan(theme.colorScheme.surface.computeLuminance()),
        );
        expect(fillLuminance, lessThan(.25));
        expect((inkLuminance + .05) / (fillLuminance + .05), greaterThan(4.5));
      } else {
        expect(fillLuminance, greaterThan(.7));
        expect((fillLuminance + .05) / (inkLuminance + .05), greaterThan(4.5));
      }
    }
  });

  testWidgets('full-width cards align and can be reordered by long press', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = InterfaceSettings.instance;
    await settings.load();
    final ids = [12, 17];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: StatefulBuilder(
                builder: (context, setState) => StudioActionGrid(
                  cards: [
                    for (final id in ids)
                      StudioActionCard(
                        key: ValueKey('drag-card-$id'),
                        cardId: 'setup-$id',
                        title: id == 12 ? 'المدرسة وأوقات الدوام' : 'الصفوف',
                        detail: id == 12
                            ? 'البيانات والعام الدراسي والحصص'
                            : null,
                        icon: Icons.school_outlined,
                        tone: StudioTone.teal,
                      ),
                  ],
                  onReorder: (from, to) {
                    setState(() {
                      ids.insert(to, ids.removeAt(from));
                      settings.reorderSetupCards(ids);
                    });
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final first = find.byKey(const ValueKey('drag-card-12'));
    final second = find.byKey(const ValueKey('drag-card-17'));
    expect(tester.getSize(first).width, 300);
    expect(tester.getSize(second).width, 300);
    expect(
      tester.getTopLeft(second).dy,
      greaterThan(tester.getBottomLeft(first).dy),
    );
    expect(find.byType(PopupMenuButton), findsNothing);
    final target = tester.getCenter(second);
    final gesture = await tester.startGesture(tester.getCenter(first));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(ids, [17, 12]);
    await settings.load();
    expect(settings.setupCardOrder, [17, 12]);
    expect(tester.takeException(), isNull);
  });
}
