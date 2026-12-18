import 'package:flutter/material.dart';

import 'studio_cards.dart';

const swapSourceColor = Color(0xff7548bd);
const swapTargetColor = Color(0xff17824f);

void showMessage(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF28314F),
    ),
  );
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ) ??
      false;
}

Widget emptyState({
  required IconData icon,
  required String title,
  required String message,
}) => Center(
  child: Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 52, color: const Color(0xFF8CA3BA)),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF6F758B)),
        ),
      ],
    ),
  ),
);

Widget pageHeading(
  String title,
  String subtitle, {
  Widget? trailing,
  IconData? icon,
  StudioTone tone = StudioTone.blue,
}) => Builder(
  builder: (context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    ),
  ),
);

/// اسم مختصر للعرض فقط؛ تبقى القيمة الأصلية في قاعدة البيانات.
String displayGradeName(Object? value) {
  var name = (value?.toString() ?? '')
      .replaceFirst(RegExp(r'^\s*الصف\s+'), '')
      .trim();
  name = name.replaceFirst(RegExp(r'\s+الابتدائي\s*$'), '').trim();
  return name;
}
