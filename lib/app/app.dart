import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/interface_settings.dart';
import '../core/glyphs.dart';
import '../core/html_dashboard_hero.dart';
import '../features/smart/smart_workspace_page.dart';
import '../core/app_icons.dart';
import '../core/studio_widgets.dart';
import '../features/setup/studio_school_page.dart';
import '../features/settings/app_settings_page.dart';

import '../core/theme.dart';
import '../core/design_widgets.dart';
import '../core/editor_navigation_guard.dart';
import '../features/conflicts/conflicts_page.dart';
import '../services/conflict_detection_service.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/smart/smart_access_dialog.dart';
import '../features/data_management/data_management_page.dart';
import '../features/data_management/availability_page.dart';
import '../features/setup/grade_daily_lessons_page.dart';
import '../features/timetable/timetable_page.dart';
import '../features/timetable/teacher_absence_page.dart';
import '../features/reports/reports_page.dart';
import '../features/notifications/jadwali_notification_center.dart';
import '../features/tools/tools_page.dart';

class TimetableApp extends StatefulWidget {
  const TimetableApp({this.settingsPreloaded = false, super.key});

  final bool settingsPreloaded;
  @override
  State<TimetableApp> createState() => _TimetableAppState();
}

class _TimetableAppState extends State<TimetableApp> {
  Future<void>? _settingsLoad;
  @override
  void initState() {
    super.initState();
    if (!widget.settingsPreloaded)
      _settingsLoad = InterfaceSettings.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: InterfaceSettings.instance,
    builder: (context, _) => MaterialApp(
      title: 'الجدول المدرسي',
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: InterfaceSettings.instance.design.motion
          ? const Duration(milliseconds: 260)
          : Duration.zero,
      themeAnimationCurve: Curves.easeOutCubic,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildAppTheme(
        design: InterfaceSettings.instance.design,
        studio: InterfaceSettings.instance.studio,
      ),
      darkTheme: buildAppTheme(
        dark: true,
        design: InterfaceSettings.instance.design,
        studio: InterfaceSettings.instance.studio,
      ),
      themeMode: InterfaceSettings.instance.themeMode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations:
              MediaQuery.disableAnimationsOf(context) ||
              !InterfaceSettings.instance.design.motion,
          textScaler: TextScaler.linear(
            MediaQuery.textScalerOf(context).scale(1) *
                InterfaceSettings.instance.fontScale,
          ),
        ),
        child: child!,
      ),
      home: _settingsLoad == null
          ? const AppShell()
          : FutureBuilder<void>(
              future: _settingsLoad,
              builder: (context, snapshot) =>
                  snapshot.connectionState == ConnectionState.done
                  ? const AppShell()
                  : const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    ),
            ),
    ),
  );
}

class AppShell extends StatefulWidget {
  const AppShell({
    this.style = 'calm',
    this.textScale = 1,
    this.onAppearance,
    super.key,
  });
  final String style;
  final double textScale;
  final void Function(String, double)? onAppearance;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool _unread = true;
  final _history = <int>[];
  final _readNotifications = <String>{};
  final _scaffold = GlobalKey<ScaffoldState>();
  int _index = 0, _focusToken = 0;
  final _editorGuard = EditorNavigationGuard();
  final _limitsGuard = EditorNavigationGuard();
  final _visited = <int>{};
  final _stalePages = <int>{};
  final _epochs = List.filled(19, 0);
  final _cachedTabs = <int, Widget>{};
  Map<String, int?>? _focusTarget;
  int _reportRequest = 0;
  int? _fullReportRequest;
  int? _availabilityTeacher;
  @override
  void initState() {
    super.initState();
    final studio = InterfaceSettings.instance.studio;
    _index = studio.remember ? studio.lastPage : studio.start;
    _visited.add(_index);
  }

  static const _destinations = <({String label, IconData icon})>[
    (label: 'الرئيسية', icon: Icons.dashboard_outlined),
    (label: 'الجدول', icon: Icons.calendar_month_outlined),
    (label: 'المعلمون', icon: Icons.people_outline),
    (label: 'الحصص المطلوبة', icon: Icons.fact_check_outlined),
    (label: 'المواد والقيود', icon: Icons.menu_book_outlined),
    (label: 'إتاحة المعلمين', icon: Icons.event_available_outlined),
    (label: 'التعارضات', icon: Icons.rule_outlined),
    (label: 'التوزيع والحلول', icon: Icons.auto_awesome_outlined),
    (label: 'الغياب والبدلاء', icon: Icons.person_off_outlined),
    (label: 'النسخ والاعتماد', icon: Icons.history_outlined),
    (label: 'التقارير', icon: Icons.print_outlined),
    (label: 'النسخ الاحتياطية', icon: Icons.backup_outlined),
    (label: 'إعدادات المدرسة', icon: Icons.settings_outlined),
    (label: 'إعداد الجدول', icon: Icons.school_outlined),
    (label: 'المزيد', icon: Icons.grid_view_outlined),
    (label: 'إعدادات التطبيق', icon: Icons.tune_outlined),
    (label: 'مختبر ماذا لو؟', icon: Glyphs.flaskConical),
    (label: 'الصفوف والشعب', icon: Icons.account_tree_outlined),
    (label: 'الحصص المخصصة لكل صف', icon: Icons.view_week_outlined),
  ];
  Future<void> _goTo(
    int index, {
    String? request,
    Map<String, int?>? focusTarget,
  }) async {
    if (index == 14) {
      final state = _scaffold.currentState;
      if (state != null && state.hasDrawer) {
        state.openDrawer();
        return;
      }
    }
    if (index == _index && request == null && focusTarget == null) return;
    InterfaceSettings.instance.stopReading();
    if (_index == 18 &&
        !await (_limitsGuard.beforeLeave?.call() ?? Future.value(true)))
      return;
    if (_index == 3 &&
        !await (_editorGuard.beforeLeave?.call() ?? Future.value(true)))
      return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      if (index == 10) {
        _fullReportRequest = request == 'full-report' ? ++_reportRequest : null;
      }
      if (focusTarget != null) {
        _focusTarget = {...focusTarget, 'token': ++_focusToken};
      }
      if (_stalePages.remove(index)) _epochs[index]++;
      _visited.add(index);
      if (_index != index) {
        if (_history.isNotEmpty && _history.last == index) {
          _history.removeLast();
        } else if (_mobileLinks.any((entry) => entry.$1 == index)) {
          _history.clear();
        } else {
          _history.add(_index);
          if (_history.length > 24) _history.removeAt(0);
        }
      }
      _index = index;
    });
    InterfaceSettings.instance.recordPage(index);
  }

  void _refreshAfterChange(int source) {
    _unread = true;
    _stalePages.addAll(_visited.where((index) => index != source));
    if (mounted && _stalePages.remove(_index)) {
      setState(() => _epochs[_index]++);
    }
  }

  void _openIssue(ConflictIssue issue) {
    _goTo(
      1,
      focusTarget: {
        'sectionId': issue.sectionId,
        'dayId': issue.dayId,
        'slotId': issue.slotId,
        'subjectId': issue.subjectId,
      },
    );
  }

  void _openTable({int? sectionId, int? teacherId}) {
    _goTo(1, focusTarget: {'sectionId': sectionId, 'teacherId': teacherId});
  }

  Widget _page(int index, {Widget? homeHeader}) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    final key = ValueKey('screen-$index-${_epochs[index]}');
    void onChanged() => _refreshAfterChange(index);
    return switch (index) {
      0 => DashboardPage(
        key: key,
        onNavigate: _goTo,
        onOpenSection: (id) => _openTable(sectionId: id),
        onOpenTeacher: (id) => _openTable(teacherId: id),
        onSubjectSaved: () => _refreshAfterChange(-1),
        onOpenFullReport: () => _goTo(10, request: 'full-report'),
        scrollHeader: homeHeader,
      ),
      1 => TimetablePage(
        key: key,
        onChanged: onChanged,
        focusTarget: _focusTarget,
        onReports: () => _goTo(10),
      ),
      2 => DataManagementPage(
        key: key,
        onChanged: onChanged,
        area: DataArea.teachers,
        onAvailability: (id) {
          _availabilityTeacher = id;
          _stalePages.add(5);
          _goTo(5);
        },
        onOpenTeacher: (id) => _openTable(teacherId: id),
      ),
      3 => DataManagementPage(
        key: key,
        onChanged: onChanged,
        area: DataArea.requirements,
        navigationGuard: _editorGuard,
      ),
      4 => DataManagementPage(
        key: key,
        onChanged: onChanged,
        area: DataArea.subjects,
        onRepair: () => _goTo(7),
      ),
      5 => AvailabilityPage(
        teacher: _availabilityTeacher,
        key: key,
        onChanged: onChanged,
        onEditTeachers: () => _goTo(2),
      ),
      6 => ConflictsPage(
        key: key,
        onArchive: () => _goTo(9),
        onNavigateToIssue: _openIssue,
      ),
      7 => TimetablePage(key: key, onChanged: onChanged, searchPage: true),
      8 => TeacherAbsencePage(key: key, onChanged: onChanged),
      9 => ToolsPage(
        key: key,
        onChanged: onChanged,
        onNavigate: _goTo,
        section: ToolsSection.versions,
      ),
      16 => SmartWorkspacePage(key: key, onNavigate: _goTo),
      10 => ReportsPage(
        key: key,
        onChanged: onChanged,
        schoolPreviewRequest: _fullReportRequest,
      ),
      11 => ToolsPage(
        key: key,
        onChanged: onChanged,
        onNavigate: _goTo,
        section: ToolsSection.backups,
      ),
      13 => StudioSchoolPage(key: key, onNavigate: _goTo),
      14 => _more(),
      15 => AppSettingsPage(key: key, onHelp: _help, onNavigate: _goTo),
      17 => GradesSectionsPage(
        onSection: (id) => _openTable(sectionId: id),
        onNeeds: () => _goTo(3),
        key: key,
        onChanged: onChanged,
      ),
      18 => GradeDailyLessonsPage(
        guard: _limitsGuard,
        key: key,
        onChanged: onChanged,
        onSchoolTimes: () => _goTo(12),
      ),
      _ => DataManagementPage(
        key: key,
        onChanged: onChanged,
        area: DataArea.settings,
      ),
    };
  }

  void _help() {
    final text = switch (_index) {
      15 => 'ابدأ من إعداد الجدول بإدخال الصفوف والأوقات والمعلمين والمواد، ثم حدد حصص كل صف وإتاحة المعلمين. افتح بطاقة «توزيع الجدول» من قسم هندسة الجدول لمراجعة الشروط والبحث عن حل. في الجدول اضغط الحصة لعرض تفاصيلها أو اضغط مطولاً لقفلها. تجد النسخ الاحتياطية داخل إعدادات التطبيق. تكرار المادة يفضّل حصة مبكرة وأخرى في السادسة أو السابعة المتاحة، دون فرض ذلك على الحل.',
      1 => 'اختر الصف واليوم من الشريط الثابت. اضغط الحصة لعرض أدواتها، واضغط مطولاً لقفلها أو فك قفلها. النقل من مقبض السحب. القفل يحمي حصة محددة؛ منع الفترة يخص المادة في كل الصفوف.',
      3 => 'اختر الصف وعدّل الأعداد. يظهر شريط الحفظ والتراجع عند أول تعديل. لن تفقد المسودة عند محاولة المغادرة دون حفظ.',
      4 => 'حدد الفترات الممنوعة على بطاقة المادة. يبقى موضع الصفحة ثابتاً بعد الحفظ. اضغط تعديل المادة لبقية التفاصيل.',
      0 => 'اسم المدرسة في بطاقتها الرئيسية. خصّص أربع بطاقات من زر تخصيص الرئيسية. يمكنك تغيير اسم المدرسة من إعدادات المدرسة.',
      _ => 'إعداد الجدول يجمع بيانات المدرسة والإتاحة والتوزيع والتقارير. في إعدادات التطبيق ستجد التعارضات والغياب والنسخ الاحتياطية.',
    };
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'دليل الاستخدام',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 14),
                Text(text),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _goTo(
                      _index == 15
                          ? 13
                          : _index == 0
                          ? 12
                          : _index == 4
                          ? 4
                          : _index == 3
                          ? 3
                          : 1,
                    );
                  },
                  child: Text(
                    _index == 15
                        ? 'فتح إعداد الجدول'
                        : _index == 0
                        ? 'فتح إعدادات المدرسة'
                        : 'الذهاب إلى الإجراء',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawer() {
    final c = Theme.of(context).colorScheme;
    void open(int i) {
      _scaffold.currentState?.closeDrawer();
      _goTo(i);
    }

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
      child: Drawer(
        backgroundColor: c.surface,
        width: MediaQuery.sizeOf(context).width.clamp(0, 418) * .85,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'القائمة',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => _scaffold.currentState?.closeDrawer(),
                    icon: const Icon(Glyphs.x, size: 19),
                  ),
                ],
              ),
              const Divider(),
              const SizedBox(height: 10),
              for (final group in const [
                ('', [0, 13, 1, 10]),
                ('إدارة المدرسة', [2, 5, 8]),
                ('أدوات الجدول', [7, 6, 16, 9]),
                ('', [15, 11]),
              ]) ...[
                if (group.$1.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 20, 12, 4),
                    child: Text(
                      group.$1,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                for (final i in group.$2)
                  ListTile(
                    dense: true,
                    minTileHeight: 46,
                    horizontalTitleGap: 10,
                    minLeadingWidth: 20,
                    selected: i == _index,
                    selectedTileColor: c.primaryContainer,
                    leading: Icon(_navIcon(i), size: 19),
                    title: Text(
                      _navTitle(i),
                      style: const TextStyle(fontSize: 14),
                    ),
                    onTap: () => open(i),
                  ),
              ],
              ListTile(
                dense: true,
                leading: const Icon(Glyphs.circleHelp),
                title: const Text('دليل الاستخدام'),
                onTap: () {
                  _scaffold.currentState?.closeDrawer();
                  _help();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _navTitle(int id) => switch (id) {
    1 => 'الجدول الدراسي',
    7 => 'توزيع الجدول',
    6 => 'فحص التعارضات',
    15 => 'الإعدادات',
    _ => _destinations[id].label,
  };
  IconData _navIcon(int id) => switch (id) {
    0 => Glyphs.house,
    1 => Glyphs.calendarDays,
    2 => Glyphs.usersRound,
    5 => Glyphs.calendarCheck2,
    6 => Glyphs.shieldCheck,
    7 => Glyphs.wandSparkles,
    8 => Glyphs.userRoundX,
    9 => Glyphs.folderClock,
    10 => Glyphs.chartColumn,
    11 => Glyphs.databaseBackup,
    13 => Glyphs.graduationCap,
    15 => Glyphs.settings,
    _ => _destinations[id].icon,
  };
  Widget _more() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'مساحة العمل',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              for (final i in [0, 13, 1, 7, 5, 8, 6, 16, 9, 10, 11, 15])
                ListTile(
                  leading: Icon(_destinations[i].icon),
                  title: Text(_destinations[i].label),
                  trailing: const Icon(Glyphs.chevronLeft, size: 18),
                  onTap: () => _goTo(i),
                ),
              ListTile(
                key: const ValueKey('studio-menu-notifications'),
                leading: const Icon(Icons.notifications_none_outlined),
                title: const Text('التنبيهات'),
                onTap: _openNotifications,
              ),
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('الوصول الذكي'),
                onTap: () => showSmartAccess(
                  context,
                  onSubjectSaved: () => _refreshAfterChange(-1),
                  onNavigate: _goTo,
                  onTeacher: (id) => _openTable(teacherId: id),
                  onSection: (id) => _openTable(sectionId: id),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int get _tab => _index == 0
      ? 0
      : _index == 1
      ? 1
      : [2, 3, 4, 5, 7, 10, 12, 13, 17, 18].contains(_index)
      ? 2
      : 3;

  /// Current screens and callbacks stay intact. Only the HTML-inspired shell changes.
  static const _desktopLinks = <int>[0, 13, 1, 10];
  static const _mobileLinks = <(int, String, IconData, String)>[
    (0, 'الرئيسية', Glyphs.house, 'main-tab-0'),
    (13, 'إعداد الجدول', Glyphs.graduationCap, 'main-tab-1'),
    (1, 'الجدول', Glyphs.calendarDays, 'main-tab-2'),
    (10, 'التقارير', Glyphs.chartColumn, 'main-tab-4'),
    (15, 'الإعدادات', Glyphs.settings, 'main-tab-settings'),
  ];

  Color _navigationTone(int index) {
    const tones = <Color>[
      Color(0xff5d78cc),
      Color(0xff208f82),
      Color(0xff9171c3),
      Color(0xffc88a51),
      Color(0xff468ca6),
      Color(0xffbe7790),
    ];
    final base = tones[index % tones.length];
    return Theme.of(context).brightness == Brightness.dark
        ? Color.lerp(base, Colors.white, .17)!
        : base;
  }

  Widget _sideLink(int index, bool compact) {
    final c = Theme.of(context).colorScheme;
    final active =
        index == _index ||
        (index == 13 && _tab == 2 && ![2, 10].contains(_index)) ||
        (index == 14 && _tab == 3 && _index != 6 && _index != 15);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('rail-destination-$index'),
          borderRadius: BorderRadius.circular(13),
          onTap: () => _goTo(index),
          child: AnimatedContainer(
            duration: InterfaceSettings.instance.design.motion
                ? const Duration(milliseconds: 190)
                : Duration.zero,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 14,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: active
                  ? c.primary.withValues(alpha: .10)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Icon(
                  _navIcon(index),
                  size: 21,
                  color: active ? c.primary : _navigationTone(index),
                ),
                if (!compact) ...[
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      _navTitle(index),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? c.primary : c.onSurfaceVariant,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideRail() {
    final ui = InterfaceSettings.instance;
    final collapsed = ui.collapsed;
    final c = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: ui.design.motion
          ? const Duration(milliseconds: 220)
          : Duration.zero,
      width: collapsed ? 80 : 230,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(left: BorderSide(color: c.outlineVariant)),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 10 : 20,
              vertical: 15,
            ),
            child: Row(
              children: [
                Image.asset(appLogo, width: 45, height: 45),
                if (!collapsed) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'جدولي',
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                            color: c.onSurface,
                          ),
                        ),
                        Text(
                          'نظام الجداول المدرسية الذكي',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final i in _desktopLinks) _sideLink(i, collapsed),
                Divider(
                  height: 25,
                  indent: 18,
                  endIndent: 18,
                  color: c.outlineVariant,
                ),
                if (!collapsed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                    child: Text(
                      'إدارة المدرسة',
                      style: TextStyle(fontSize: 11, color: c.onSurfaceVariant),
                    ),
                  ),
                for (final i in [2, 5, 8]) _sideLink(i, collapsed),
                if (!collapsed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
                    child: Text(
                      'أدوات الجدول',
                      style: TextStyle(fontSize: 11, color: c.onSurfaceVariant),
                    ),
                  ),
                for (final i in [7, 6, 16, 9, 15, 11, 14])
                  _sideLink(i, collapsed),
              ],
            ),
          ),
          IconButton(
            tooltip: collapsed ? 'توسيع القائمة' : 'طي القائمة',
            icon: Icon(
              collapsed
                  ? Icons.keyboard_double_arrow_left
                  : Icons.keyboard_double_arrow_right,
            ),
            onPressed: () {
              ui.collapsed = !ui.collapsed;
              ui.save();
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // A real, data-backed notification centre; it is loaded again on each
  // opening and never substitutes sample figures for the current school.
  void _openNotifications() {
    setState(() => _unread = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (dialogContext) => Scaffold(
          body: Column(
            children: [
              SchoolBanner(child: _topBar(false, notices: dialogContext)),
              Expanded(
                child: JadwaliNotificationPanel(
                  readNotices: _readNotifications,
                  onNavigate: (destination) => _goTo(destination),
                ),
              ),
            ],
          ),
          bottomNavigationBar: _bottomBar(
            onChoose: (i) {
              Navigator.pop(dialogContext);
              _goTo(i);
            },
          ),
        ),
      ),
    );
  }

  Widget _topBar(bool wide, {BuildContext? notices}) {
    void closeNotices() {
      if (notices != null) Navigator.pop(notices);
    }

    final ui = InterfaceSettings.instance;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = studioInk(ui.studio.colors(dark)['nav']!);
    final narrow = MediaQuery.sizeOf(context).width < 354;
    Widget tool(
      String key,
      String label,
      IconData glyph,
      VoidCallback action, {
      bool dot = false,
    }) => SizedBox(
      width: narrow ? 39 : 43,
      height: 44,
      child: IconButton(
        key: ValueKey(key),
        tooltip: label,
        onPressed: action,
        padding: EdgeInsets.zero,
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(glyph, size: 20, color: ink),
            if (dot)
              Positioned(
                right: -3,
                top: -3,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white),
                    color: const Color(0xffff9c42),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    final divider = Container(
      height: 16,
      width: 1,
      color: ink.withValues(alpha: .22),
    );
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: _index == 0 && notices == null ? 66 : 62,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: wide ? 18 : 6,
            end: narrow ? 10 : 16,
          ),
          child: Row(
            children: [
              if (!wide)
                if (notices == null && [0, 1, 10, 13, 15].contains(_index))
                  tool(
                    'top-studio-menu',
                    'القائمة',
                    Glyphs.menu,
                    () => _goTo(14),
                  )
                else
                  tool(
                    'top-back',
                    'رجوع',
                    Glyphs.arrowRight,
                    notices != null
                        ? closeNotices
                        : () => _goTo(_history.lastOrNull ?? 0),
                  ),
              if (wide)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Text(
                    _navTitle(_index),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
              if (wide)
                const Spacer()
              else
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const ValueKey('top-settings'),
                      onPressed: () {
                        closeNotices();
                        _goTo(15);
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        foregroundColor: ink,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              appLogo,
                              width: 32,
                              height: 32,
                              semanticLabel: 'تنظيم الحصص',
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'جدولي',
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (wide)
                TextButton.icon(
                  onPressed: () => showSmartAccess(
                    context,
                    onSubjectSaved: () => _refreshAfterChange(-1),
                    onNavigate: _goTo,
                    onTeacher: (id) => _openTable(teacherId: id),
                    onSection: (id) => _openTable(sectionId: id),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: ink.withValues(alpha: .12),
                    foregroundColor: ink,
                  ),
                  icon: const Icon(Glyphs.search, size: 18),
                  label: const Text('ابحث عن معلم، صف أو أداة…     '),
                ),
              if (wide) const SizedBox(width: 14),
              Container(
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: ink.withValues(alpha: .23)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!wide)
                      tool('top-search', 'البحث', Glyphs.search, () {
                        closeNotices();
                        showSmartAccess(
                          context,
                          onSubjectSaved: () => _refreshAfterChange(-1),
                          onNavigate: _goTo,
                          onTeacher: (id) => _openTable(teacherId: id),
                          onSection: (id) => _openTable(sectionId: id),
                        );
                      }),
                    if (!wide) divider,
                    tool(
                      'top-studio-theme',
                      dark ? 'الوضع النهاري' : 'الوضع الليلي',
                      dark ? Glyphs.sun : Glyphs.moonStar,
                      () => ui.changeTheme(
                        dark ? ThemeMode.light : ThemeMode.dark,
                      ),
                    ),
                    divider,
                    tool(
                      'top-notifications',
                      'التنبيهات',
                      Glyphs.bell,
                      notices == null ? _openNotifications : closeNotices,
                      dot: _unread,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar({ValueChanged<int>? onChoose}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ui = InterfaceSettings.instance;
    final ink = studioInk(ui.studio.colors(dark)['nav']!);
    final primary = ui.studio.colors(false)['nav']!;
    final selected = _mobileLinks.any((item) => item.$1 == _index)
        ? _index
        : ([11, 14].contains(_index)
              ? 15
              : [5, 8, 6, 9, 16].contains(_index)
              ? 1
              : 13);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 7, 16, 20),
        child: Container(
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            gradient: SchoolBanner.gradient(context, dock: true),
            borderRadius: BorderRadius.circular(99),
            boxShadow: [
              BoxShadow(
                color: primary.withValues(alpha: .21),
                blurRadius: 22,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              for (final (index, title, icon, key) in _mobileLinks)
                Expanded(
                  flex: selected == index
                      ? 12
                      : index == 13
                      ? 11
                      : 10,
                  child: Semantics(
                    button: true,
                    selected: selected == index,
                    child: GestureDetector(
                      key: ValueKey(key),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (onChoose != null) {
                          onChoose(index);
                        } else {
                          _goTo(index);
                        }
                      },
                      child: AnimatedContainer(
                        duration: ui.design.motion
                            ? const Duration(milliseconds: 175)
                            : Duration.zero,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: selected == index ? ink : Colors.transparent,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 4,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              icon,
                              size: 20,
                              color: selected == index ? primary : ink,
                            ),
                            const SizedBox(height: 4),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: selected == index
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected == index ? primary : ink,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: InterfaceSettings.instance,
    builder: (context, _) => PopScope(
      canPop: _index == 0 && !InterfaceSettings.instance.reading,
      onPopInvokedWithResult: (didPop, result) {
        if (InterfaceSettings.instance.reading) {
          InterfaceSettings.instance.stopReading();
          return;
        }
        if (!didPop) _goTo(_index == 7 ? 6 : 0);
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final ui = InterfaceSettings.instance;
            final wide =
                constraints.maxWidth > 900 && ui.desktopRail && !ui.reading;
            final homeHeader = !ui.reading ? _topBar(wide) : null;
            final pages = IndexedStack(
              index: _index,
              children: List.generate(
                19,
                (i) => TickerMode(
                  enabled: _index == i,
                  child: i == _index
                      ? _cachedTabs[i] = _page(i, homeHeader: homeHeader)
                      : _cachedTabs[i] ?? const SizedBox.shrink(),
                ),
              ),
            );
            final main = Column(
              children: [
                if (homeHeader != null && _index != 0)
                  SchoolBanner(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 1, end: 0),
                      duration: ui.design.motion
                          ? const Duration(milliseconds: 275)
                          : Duration.zero,
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) => Padding(
                        padding: EdgeInsets.only(bottom: t * 116),
                        child: child,
                      ),
                      child: homeHeader,
                    ),
                  ),
                Expanded(
                  child: ScreenEntrance(page: _index, child: pages),
                ),
              ],
            );
            return Scaffold(
              key: _scaffold,
              drawerEnableOpenDragGesture: false,
              drawer: wide || ui.reading ? null : _drawer(),
              body: SafeArea(
                top: ui.reading,
                child: wide
                    ? Row(
                        children: [
                          _sideRail(),
                          Expanded(child: main),
                        ],
                      )
                    : main,
              ),
              bottomNavigationBar: wide || ui.reading ? null : _bottomBar(),
            );
          },
        ),
      ),
    ),
  );
}
