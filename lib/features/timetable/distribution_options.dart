import 'package:flutter/material.dart';

import '../../core/interface_settings.dart';
import 'schedule_dialog.dart';

Future<Map<String, Object?>?> showDistributionOptions(
  BuildContext context, {
  bool deep = false,
}) {
  var profile = 'minimal_changes';
  var seconds = deep ? 180 : 30;
  final weights = Map<String, int>.from(
    InterfaceSettings.instance.softPriorities,
  );
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, update) => ScheduleDialog(
        icon: Icons.manage_search_rounded,
        title: deep ? 'بحث معمّق على الهاتف' : 'خيارات توزيع الحصص',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (deep) ...[
              const Text(
                'يبحث عن تبديلات تتيح إدراج الحصص المتبقية. يعمل على هاتفك دون إنترنت.',
              ),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: profile,
              isExpanded: true,
              itemHeight: null,
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(labelText: 'الأولوية'),
              items: const [
                DropdownMenuItem(
                  value: 'all',
                  child: Text('مقارنة الأولويات الثلاث'),
                ),
                DropdownMenuItem(
                  value: 'minimal_changes',
                  child: Text('أقل تغيير في الجدول'),
                ),
                DropdownMenuItem(
                  value: 'teacher_gaps',
                  child: Text('تقليل فراغات المعلمين'),
                ),
                DropdownMenuItem(
                  value: 'balanced_subjects',
                  child: Text('توازن توقيت المواد'),
                ),
              ],
              onChanged: (value) {
                if (value != null) update(() => profile = value);
              },
            ),
            SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: seconds,
              isExpanded: true,
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                labelText: 'وقت البحث لكل أولوية',
              ),
              items: const [
                DropdownMenuItem(value: 30, child: Text('30 ثانية')),
                DropdownMenuItem(value: 60, child: Text('دقيقة')),
                DropdownMenuItem(value: 180, child: Text('3 دقائق')),
                DropdownMenuItem(value: 600, child: Text('10 دقائق')),
              ],
              onChanged: (value) {
                if (value != null) update(() => seconds = value);
              },
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: const Text(
                'تفضيلات متقدمة',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'يتقيّد البحث بالمنع والحصص المثبّتة.',
                style: TextStyle(fontSize: 12),
              ),
              children: [
                for (final item in const {
                  'spacing': 'فصل حصتي المادة',
                  'gaps': 'تقليل فراغات المعلمين',
                  'balance': 'توازن الأيام والمواد',
                }.entries)
                  DropdownButtonFormField<int>(
                    initialValue: weights[item.key],
                    isExpanded: true,
                    decoration: InputDecoration(labelText: item.value),
                    items: const [
                      DropdownMenuItem(value: 1, child: Text('عادية')),
                      DropdownMenuItem(value: 2, child: Text('مهمة')),
                      DropdownMenuItem(value: 3, child: Text('مهمة جداً')),
                    ],
                    onChanged: (v) {
                      if (v != null) update(() => weights[item.key] = v);
                    },
                  ),
              ],
            ),
            SizedBox(height: 12),
            Text('يمكنك إيقاف البحث في أي وقت ومراجعة أفضل نتيجة.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              InterfaceSettings.instance.softPriorities = weights;
              InterfaceSettings.instance.save();
              Navigator.pop(dialogContext, {
                'profile': profile,
                'seconds': seconds,
              });
            },
            child: Text('بدء البحث'),
          ),
        ],
      ),
    ),
  );
}
