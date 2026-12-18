import 'package:flutter/material.dart';

import '../../core/interface_settings.dart';
import '../../core/studio_widgets.dart';
import '../../core/studio_cards.dart';
import '../../core/glyphs.dart';
import '../../data/database_service.dart';

class StudioSchoolPage extends StatefulWidget {
  const StudioSchoolPage({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;

  @override
  State<StudioSchoolPage> createState() => _StudioSchoolPageState();
}

class _StudioSchoolPageState extends State<StudioSchoolPage> {
  late final _profile = _load();

  Future<(String, String, Map<String, Object?>)> _load() async {
    final db = DatabaseService.instance;
    return (
      '${(await db.getSettings())['school_name'] ?? 'المدرسة'}',
      studioNumber(
        (await (await db.database).query(
          'school_days',
          where: 'is_active=1',
        )).length,
      ),
      await db.summary(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _profile,
      builder: (context, snapshot) {
        final (name, year, stats) =
            snapshot.data ?? ('المدرسة', '', const <String, Object?>{});
        String count(String key) => studioNumber(stats[key] ?? '—');
        return ListView(
          key: const ValueKey('school-setup-list'),
          padding: const EdgeInsets.fromLTRB(14, 24, 14, 18),
          children: [
            const Text(
              'إعداد الجدول',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            _section('البيانات الأساسية', [
              (
                12,
                'المدرسة وأوقات الدوام',
                '$name · $year أيام دوام',
                Glyphs.school,
              ),
              (
                17,
                'الصفوف والشعب',
                '${count('عدد الصفوف')} صفوف دراسية',
                Glyphs.graduationCap,
              ),
              (
                2,
                'المعلمون',
                '${count('عدد المعلمين')} معلمين · النصاب والاختصاصات',
                Glyphs.usersRound,
              ),
              (
                4,
                'المواد الدراسية',
                "${count('عدد المواد')} مواد · القيود والتفضيلات",
                Glyphs.bookOpen,
              ),
              (
                3,
                'متطلبات الحصص',
                '${count('الحصص المطلوبة')} حصة أسبوعية مطلوبة',
                Glyphs.layoutGrid,
              ),
              (18, 'الحصص اليومية', 'عدد الحصص لكل صف في اليوم', Glyphs.clock3),
            ]),
            _section('هندسة الجدول', const [
              (
                7,
                'توزيع الجدول',
                'توزيع جديد أو تحسين الجدول الحالي',
                Glyphs.wandSparkles,
              ),
              (
                5,
                'إتاحة المعلمين',
                'اختيار أوقات المنع حسب المعلم والصف',
                Glyphs.calendarCheck2,
              ),
              (
                8,
                'الغياب والبدلاء',
                'معالجة الغياب اليومي والجزئي',
                Glyphs.userRoundX,
              ),
              (
                6,
                'فحص التعارضات',
                'مراجعة القيود وإصلاح التعارضات',
                Glyphs.shieldCheck,
              ),
              (
                16,
                'مختبر ماذا لو؟',
                'تجربة تعديلات دون اعتمادها',
                Glyphs.flaskConical,
              ),
              (9, 'النسخ والاعتماد', 'استعراض إصدارات الجدول', Glyphs.history),
            ]),
          ],
        );
      },
    );
  }

  Widget _section(String title, List<(int, String, String, IconData)> items) {
    final ui = InterfaceSettings.instance;
    final byId = {for (final item in items) item.$1: item};
    const toneById = {
      12: StudioTone.lavender,
      17: StudioTone.peach,
      2: StudioTone.blue,
      4: StudioTone.rose,
      3: StudioTone.teal,
      18: StudioTone.peach,
      7: StudioTone.lavender,
      5: StudioTone.teal,
      8: StudioTone.peach,
      6: StudioTone.blue,
      16: StudioTone.rose,
      9: StudioTone.gold,
    };
    final orderedIds = {
      ...ui.setupCardOrder.where(byId.containsKey),
      ...byId.keys,
    }.toList();
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                items.first.$1 == 12 ? Glyphs.school : Glyphs.layoutGrid,
                color: Theme.of(context).colorScheme.primary,
                size: 19,
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          StudioActionGrid(
            onReorder: (from, to) {
              final ids = [...orderedIds];
              ids.insert(to, ids.removeAt(from));
              setState(() {
                ui.reorderSetupCards(ids);
              });
            },
            cards: [
              for (final (id, label, detail, icon) in orderedIds.map(
                (id) => byId[id]!,
              ))
                StudioActionCard(
                  key: ValueKey('more-destination-$id'),
                  cardId: 'setup-$id',
                  title: label,
                  detail: detail,
                  icon: icon,
                  tone: toneById[id]!,
                  onTap: () => widget.onNavigate(id),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
