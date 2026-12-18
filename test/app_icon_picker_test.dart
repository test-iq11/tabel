import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iraqi_school_timetable/core/app_icons.dart';
import 'package:iraqi_school_timetable/core/interface_settings.dart';

void main() {
  testWidgets(
    'Only the organizing logo remains after upgrading from another icon',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'ui_app_icon': 4,
        'ui_font_scale': 1.1,
      });
      await InterfaceSettings.instance.load();
      expect(
        (await SharedPreferences.getInstance()).containsKey('ui_app_icon'),
        isFalse,
      );
      expect(InterfaceSettings.instance.fontScale, 1.1);
      final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
      expect(
        assets.listAssets().where((a) => a.startsWith('assets/app_icon/')),
        [appLogo],
      );
      expect(appLogo, endsWith('jadwali_icon_06.png'));
      expect((await rootBundle.load(appLogo)).lengthInBytes, greaterThan(100));
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, isNot(contains('activity-alias')));
      expect(
        'android.intent.category.LAUNCHER'.allMatches(manifest),
        hasLength(1),
      );
    },
  );
}
