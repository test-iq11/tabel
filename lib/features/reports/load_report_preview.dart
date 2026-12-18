import '../../services/load_report.dart';
import '../../core/studio_cards.dart';

import 'package:flutter/material.dart';

import '../../core/ui_helpers.dart';
import '../../core/studio_widgets.dart';

/// The curriculum is independent of whether a timetable has been generated.
/// Each section keeps its own column, even for multiple sections of a grade.
List<List<String>> subjectLoadRows({
  required List<Map<String, Object?>> sections,
  required List<Map<String, Object?>> subjects,
  required List<Map<String, Object?>> requirements,
}) {
  final values = {
    for (final req in requirements)
      (req['section_id'], req['subject_id']):
          int.tryParse('${req['weekly_lessons']}') ?? 0,
  };
  final labels = [for (final s in sections) displayGradeName(s['grade_name'])];
  final columns = List.filled(sections.length, 0);
  final result = <List<String>>[
    [
      'المادة',
      for (final (i, s) in sections.indexed)
        labels[i].isEmpty
            ? '${s['section_name'] ?? s['name'] ?? s['id']}'
            : labels.where((label) => label == labels[i]).length > 1
            ? '${labels[i]} / ${s['section_name'] ?? s['name'] ?? s['id']}'
            : labels[i],
      'المجموع',
    ],
  ];
  int total = 0;
  for (final subject in subjects) {
    final row = ['${subject['name']}'];
    int sum = 0;
    for (final (i, section) in sections.indexed) {
      final n = values[(section['id'], subject['id'])] ?? 0;
      row.add('$n');
      columns[i] += n;
      sum += n;
    }
    total += sum;
    result.add([...row, '$sum']);
  }
  result.add(['المجموع', for (final n in columns) '$n', '$total']);
  return result;
}

class LoadReportPreview extends StatelessWidget {
  const LoadReportPreview({
    super.key,
    required this.rows,
    this.kind = LoadReportKind.subjects,
  });
  final LoadReportKind kind;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (rows.length < 3 || rows.first.length < 3) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(kind.emptyMessage),
      );
    }
    final total = int.parse(rows.last[kind.totalColumn(rows.first.length)]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  kind.title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    '${studioNumber(total)} حصة',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, bounds) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final firstWidth = (bounds.maxWidth * .35).clamp(104.0, 164.0);
            final cellWidth =
                ((bounds.maxWidth - firstWidth) / (rows.first.length - 1))
                    .clamp(63.0 * scale, 180.0 * scale);
            final height = 48.0 * scale;
            Widget cell(int i, int j) {
              final footer = i == rows.length - 1;
              final tone = kind.tone(j, rows.first.length, rows[i][j]);
              final ink = switch (tone) {
                LoadCell.highlight => StudioTone.teal.ink(context),
                LoadCell.remaining => StudioTone.gold.ink(context),
                LoadCell.over => colors.error,
                LoadCell.normal => null,
              };
              final heading = i == 0;
              final label = rows[i][j];
              return Container(
                width: j == 0
                    ? firstWidth
                    : kind == LoadReportKind.requirements &&
                          j == 2 &&
                          cellWidth < 116
                    ? 116
                    : cellWidth,
                height: height,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                decoration: BoxDecoration(
                  color: heading || footer
                      ? (tone == LoadCell.highlight
                            ? const Color(0xff08736a)
                            : footer
                            ? const Color(0xff212554)
                            : const Color(0xff5146ce))
                      : ink?.withValues(alpha: .1) ??
                            (j == 0
                                ? colors.primary.withValues(alpha: .08)
                                : i.isEven
                                ? colors.surfaceContainerLow
                                : colors.surface),
                  border: BorderDirectional(
                    bottom: BorderSide(color: colors.outlineVariant),
                    end: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: Tooltip(
                  message: label,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      fontWeight: footer || ink != null || heading || j == 0
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: heading || footer
                          ? Colors.white
                          : ink ?? colors.onSurface,
                    ),
                  ),
                ),
              );
            }

            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        for (int i = 0; i < rows.length; i++) cell(i, 0),
                      ],
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Column(
                          children: [
                            for (int i = 0; i < rows.length; i++)
                              Row(
                                children: [
                                  for (int j = 1; j < rows[i].length; j++)
                                    cell(i, j),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (firstWidth +
                        cellWidth * (rows.first.length - 1) +
                        (kind == LoadReportKind.requirements && cellWidth < 116
                            ? 116 - cellWidth
                            : 0) >
                    bounds.maxWidth + .1)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      'مرّر أفقيًا لعرض بقية الأعمدة',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
