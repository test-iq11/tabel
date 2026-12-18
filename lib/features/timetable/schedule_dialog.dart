import 'package:flutter/material.dart';

import '../../core/studio_cards.dart';
import '../../services/preflight_inspection_service.dart';

/// Short explanations wrap their content. Long checks scroll independently
/// of the actions, except on very short screens where everything scrolls.
class ScheduleDialog extends StatelessWidget {
  const ScheduleDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.content,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = theme.textTheme.labelLarge!.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1.5,
    );
    final heading = Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, color: colors.primary, size: 22),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium!.copyWith(
              color: colors.onSurface,
              fontSize: 17,
              height: 1.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        const SizedBox(height: 12),
        if (actions.length == 2)
          Row(
            children: [
              Expanded(flex: 3, child: actions.last),
              const SizedBox(width: 8),
              Flexible(flex: 1, fit: FlexFit.loose, child: actions.first),
            ],
          )
        else
          for (final action in actions.reversed)
            SizedBox(width: double.infinity, child: action),
      ],
    );
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: content,
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: colors.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        constraints: const BoxConstraints(maxWidth: 520),
        child: Theme(
          data: theme.copyWith(
            filledButtonTheme: FilledButtonThemeData(
              style: theme.filledButtonTheme.style?.copyWith(
                textStyle: WidgetStatePropertyAll(label),
                minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(textStyle: label),
            ),
          ),
          child: DefaultTextStyle(
            style: theme.textTheme.bodyMedium!.copyWith(
              fontSize: 13,
              height: 1.65,
              color: colors.onSurface,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  if (bounds.maxHeight <
                      MediaQuery.textScalerOf(context).scale(260)) {
                    return SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [heading, body, footer],
                      ),
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading,
                      Flexible(child: SingleChildScrollView(child: body)),
                      footer,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PreflightDialog extends StatelessWidget {
  const PreflightDialog({
    super.key,
    required this.result,
    required this.allowContinue,
  });
  final PreflightResult result;
  final bool allowContinue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget count(String label, int n, IconData icon, Color ink) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: ink),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '$label: $n',
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final ok = StudioTone.teal.ink(context);
    final warn = StudioTone.gold.ink(context);
    return ScheduleDialog(
      icon: Icons.fact_check_outlined,
      title: 'الفحص الذكي قبل التوزيع',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              count(
                'موانع',
                result.blockers,
                result.canStart ? Icons.check_circle_outline : Icons.block,
                result.canStart ? ok : colors.error,
              ),
              const SizedBox(width: 8),
              count(
                'ملاحظات',
                result.warnings,
                Icons.info_outline,
                result.warnings == 0 ? ok : warn,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            !result.canStart
                ? 'عالج الموانع أولًا لتتمكّن من بدء التوزيع.'
                : result.findings.isEmpty
                ? 'لم تُكتشف مشكلات في الإعدادات الأساسية.'
                : 'يمكنك متابعة التوزيع ومراجعة النتيجة قبل الحفظ.',
          ),
          for (final finding in result.findings) _FindingCard(finding),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إغلاق'),
        ),
        if (allowContinue && result.canStart)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('متابعة إلى التوزيع'),
          ),
      ],
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard(this.finding);
  final PreflightFinding finding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = finding.blocking ? colors.error : StudioTone.gold.ink(context);
    final lines = finding.message.split('\n');
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: finding.blocking
            ? colors.error.withValues(alpha: .06)
            : StudioTone.gold.surface(context),
        border: Border.all(color: ink.withValues(alpha: .18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                finding.blocking ? Icons.error_outline : Icons.info_outline,
                color: ink,
                size: 20,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  finding.title,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(lines.first),
          if (lines.length > 1)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              shape: const Border(),
              title: const Text(
                'عرض التفاصيل',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              children: [
                for (final detail in lines.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(detail),
                  ),
              ],
            ),
          const Divider(height: 16),
          Text(
            finding.recommendation,
            style: TextStyle(fontSize: 12, color: colors.onSurface),
          ),
        ],
      ),
    );
  }
}
