import 'package:flutter/material.dart';

import '../../core/studio_widgets.dart';

class BlockedPeriodGrid extends StatelessWidget {
  const BlockedPeriodGrid({
    super.key,
    required this.subjectId,
    required this.slots,
    required this.blocked,
    required this.pending,
    required this.onChanged,
  });

  final int subjectId;
  final List<Map<String, Object?>> slots;
  final Set<Object?> blocked;
  final Set<String> pending;
  final void Function(Map<String, Object?> slot, bool value) onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = slots.where((slot) => blocked.contains(slot['id'])).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'الفترات الممنوعة',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              '${studioNumber(count)} من ${studioNumber(slots.length)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: count == 0 ? colors.onSurfaceVariant : colors.error,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final columns =
                (constraints.maxWidth /
                        MediaQuery.textScalerOf(context).scale(132))
                    .floor()
                    .clamp(1, 4);
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final (i, slot) in slots.indexed)
                  SizedBox(
                    width: columns == 2 && i == slots.length - 1 && i.isEven
                        ? constraints.maxWidth
                        : width,
                    child: _period(context, slot),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _period(BuildContext context, Map<String, Object?> slot) {
    final colors = Theme.of(context).colorScheme;
    final selected = blocked.contains(slot['id']);
    final busy = pending.contains('$subjectId:${slot['id']}');
    final ink = selected ? colors.error : colors.onSurface;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: ValueKey('block-$subjectId-${slot['id']}'),
        onPressed: busy ? null : () => onChanged(slot, !selected),
        style: OutlinedButton.styleFrom(
          backgroundColor: selected
              ? colors.error.withValues(alpha: .08)
              : colors.surfaceContainerLow,
          foregroundColor: ink,
          minimumSize: const Size(0, 48),
          side: BorderSide(
            color: selected
                ? colors.error.withValues(alpha: .45)
                : colors.outlineVariant,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                selected ? Icons.block : Icons.radio_button_unchecked,
                size: 17,
                color: selected ? ink : colors.primary,
              ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                '${slot['name']}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
