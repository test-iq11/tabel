import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// A shared, keyboard-aware editor. The heading stays visible as fields scroll.
Future<T?> showEditor<T>(
  BuildContext context,
  String title,
  StatefulWidgetBuilder content,
) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0x70212947),
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (ctx) {
    final palette = Theme.of(ctx).colorScheme;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .9,
          ),
          child: Material(
            key: const ValueKey('editor-sheet'),
            color: palette.surface,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(23)),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(18, 7, 10, 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'إغلاق',
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 19),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: palette.outlineVariant),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: Theme(
                        data: Theme.of(ctx).copyWith(
                          inputDecorationTheme: InputDecorationTheme(
                            isDense: true,
                            filled: true,
                            fillColor: palette.surfaceContainerLow,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 13,
                              horizontal: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: palette.outlineVariant,
                              ),
                            ),
                          ),
                        ),
                        child: StatefulBuilder(builder: content),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  },
);

Widget formStack(List<Widget> children, {double gap = 14}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  mainAxisSize: MainAxisSize.min,
  spacing: gap,
  children: children,
);
Widget labeled(String caption, Widget child) => formStack([
  Text(
    caption,
    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
  ),
  child,
], gap: 6);
Widget editField(
  String label,
  TextEditingController controller, {
  bool number = false,
  Key? key,
}) => labeled(
  label,
  Semantics(
    label: label,
    child: TextField(
      key: key,
      controller: controller,
      textAlign: number ? TextAlign.center : TextAlign.start,
      style: const TextStyle(fontSize: 15),
      keyboardType: number ? TextInputType.number : TextInputType.text,
      textInputAction: TextInputAction.next,
    ),
  ),
);
Widget pair(Widget first, Widget second) => LayoutBuilder(
  builder: (ctx, box) =>
      box.maxWidth < 265 || MediaQuery.textScalerOf(ctx).scale(14) > 18
      ? formStack([first, second])
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        ),
);
Widget sheetAction(
  String label,
  VoidCallback? action, {
  IconData icon = Icons.save_outlined,
  bool danger = false,
  Key? key,
}) => FilledButton.icon(
  key: key,
  onPressed: action,
  icon: Icon(icon, size: 18),
  label: Text(label),
  style: FilledButton.styleFrom(
    minimumSize: const Size(0, 46),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    backgroundColor: danger ? const Color(0xffffedf1) : null,
    foregroundColor: danger ? const Color(0xffaa2140) : null,
  ),
);
Widget sheetNote(BuildContext ctx, String text) {
  final colors = Theme.of(ctx).colorScheme;
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: colors.primary.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        color: colors.primary,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}
