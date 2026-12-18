import 'package:flutter/material.dart';

import 'interface_settings.dart';
import 'glyphs.dart';

/// Section colours from Studio's lesson palette, paired with readable ink.
enum StudioTone {
  lavender(Color(0xffe4d9fa), Color(0xff5547d9), Color(0xffd9c2fb)),
  green(Color(0xffd7edce), Color(0xff365c35), Color(0xffc1e7b4)),
  peach(Color(0xfff9dfcb), Color(0xffcc5309), Color(0xfff6c093)),
  blue(Color(0xffdce6fa), Color(0xff2366cd), Color(0xffb7d0ff)),
  gold(Color(0xfff7ebc5), Color(0xff6f5315), Color(0xfff2d48c)),
  rose(Color(0xfff5dce7), Color(0xff9539af), Color(0xffefb6d2)),
  teal(Color(0xffd2ebeb), Color(0xff008778), Color(0xffa9e4e2));

  const StudioTone(this.tint, this.lightInk, this.darkInk);
  final Color tint, lightInk, darkInk;

  Color ink(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkInk : lightInk;

  Color surface(BuildContext context, {bool vivid = false}) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final shade = dark ? lightInk : tint;
    return Color.alphaBlend(
      shade.withValues(alpha: vivid ? (dark ? .55 : .85) : (dark ? .25 : .43)),
      theme.colorScheme.surface,
    );
  }
}

class StudioCard extends StatelessWidget {
  const StudioCard({
    super.key,
    required this.child,
    required this.tone,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.selected = false,
  });

  final Widget child;
  final StudioTone tone;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ui = InterfaceSettings.instance;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(ui.studio.radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected
            ? tone.surface(context, vivid: true)
            : dark
            ? Color.lerp(scheme.surface, Colors.white, .018)
            : scheme.surface,
        borderRadius: radius,
        border: Border.all(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
        boxShadow: ui.studio.shadow
            ? [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: .025),
                  blurRadius: 13,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: padding,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: scheme.onSurface),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class StudioIcon extends StatelessWidget {
  const StudioIcon(this.icon, {super.key, required this.tone, this.size = 38});

  final IconData icon;
  final StudioTone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: tone.ink(context).withValues(alpha: .10),
      borderRadius: BorderRadius.circular(size / 3.5),
    ),
    child: Icon(icon, color: tone.ink(context), size: size * .52),
  );
}

class StudioActionCard extends StatelessWidget {
  const StudioActionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.tone,
    this.detail,
    this.onTap,
    this.cardId,
  });

  final String title;
  final String? detail;
  final IconData icon;
  final StudioTone tone;
  final VoidCallback? onTap;
  final String? cardId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StudioCard(
      tone: tone,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 55),
        child: Row(
          children: [
            StudioIcon(icon, tone: tone, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.65,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Glyphs.chevronLeft, size: 16, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// Keep the user's ordering and use a single full-width row per destination.
class StudioActionGrid extends StatelessWidget {
  const StudioActionGrid({super.key, required this.cards, this.onReorder});
  final List<StudioActionCard> cards;
  final void Function(int from, int to)? onReorder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: InterfaceSettings.instance,
    builder: (context, _) => LayoutBuilder(
      builder: (context, bounds) {
        const gap = 10.0;
        final width = bounds.maxWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (index, card) in cards.indexed)
              SizedBox(
                key: ValueKey(card.key ?? card.cardId ?? index),
                width: width,
                child: onReorder == null || card.cardId == null
                    ? card
                    : DragTarget<String>(
                        onWillAcceptWithDetails: (details) =>
                            details.data != card.cardId &&
                            cards.any((item) => item.cardId == details.data),
                        onAcceptWithDetails: (details) => onReorder!(
                          cards.indexWhere(
                            (item) => item.cardId == details.data,
                          ),
                          index,
                        ),
                        builder: (context, candidates, _) =>
                            LongPressDraggable<String>(
                              data: card.cardId,
                              maxSimultaneousDrags: 1,
                              feedback: SizedBox(
                                width: width,
                                child: Material(
                                  color: Colors.transparent,
                                  child: card,
                                ),
                              ),
                              childWhenDragging: Opacity(
                                opacity: .4,
                                child: card,
                              ),
                              child: Opacity(
                                opacity: candidates.isEmpty ? 1 : .65,
                                child: card,
                              ),
                            ),
                      ),
              ),
          ],
        );
      },
    ),
  );
}
