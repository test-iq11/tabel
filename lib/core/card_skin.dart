import 'package:flutter/material.dart';

BoxDecoration panelDecoration(
  BuildContext context, {
  Color? surface,
  double baseRadius = 22,
  bool shadow = true,
}) {
  final scheme = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: surface ?? scheme.surface,
    borderRadius: BorderRadius.circular(baseRadius),
    border: Border.all(color: scheme.outlineVariant),
    boxShadow: shadow
        ? [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: .035),
              blurRadius: 13,
              offset: const Offset(0, 4),
            ),
          ]
        : null,
  );
}

class JadwaliCard extends StatelessWidget {
  const JadwaliCard({
    super.key,
    required this.child,
    this.color,
    this.margin,
    this.shape,
    this.clipBehavior,
  });
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry? margin;
  final ShapeBorder? shape;
  final Clip? clipBehavior;
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: margin ?? EdgeInsets.zero,
      color: color ?? Theme.of(context).colorScheme.surface,
      shape: shape,
      clipBehavior: clipBehavior ?? Clip.antiAlias,
      child: child,
    );
  }
}
