import 'package:flutter/material.dart';

import 'interface_settings.dart';
import 'timetable_palette.dart';

String studioNumber(Object value) => '$value'.replaceAllMapped(
  RegExp(r'[0-9]'),
  (match) => '٠١٢٣٤٥٦٧٨٩'[int.parse(match[0]!)],
);

Color studioInk(Color background) => background.computeLuminance() > .179
    ? const Color(0xff151b23)
    : Colors.white;

int? studioSubjectIndex(String name) => TimetablePalette.studioIndex(name);

(String, Color, Color) studioSubject(int id, String name) {
  if (studioSubjectIndex(name) case final index?) {
    final (_, symbol, background, border) =
        TimetablePalette.studioSubjects[index];
    return (symbol, Color(background), Color(border));
  }
  return (
    name.isEmpty ? '•' : name.characters.first,
    Color(TimetablePalette.tint(id)),
    Color(TimetablePalette.accent(id)),
  );
}

/// The dashboard and weekly timetable share subject colours and user overrides.
(Color, Color, Color) lessonPalette(
  ColorScheme scheme,
  int subject,
  String name,
) {
  final studio = InterfaceSettings.instance.studio;
  final dark = scheme.brightness == Brightness.dark;
  final accent =
      studio.subjectBorders[subject] ??
      switch (studioSubjectIndex(name)) {
        0 => const Color(0xff008677),
        1 => const Color(0xff235fcc),
        2 => const Color(0xff547916),
        3 => const Color(0xff7742c7),
        4 => const Color(0xffaf6905),
        5 => const Color(0xffca3774),
        6 => const Color(0xff0087a5),
        _ =>
          name.contains('اجتماع')
              ? const Color(0xffcd581b)
              : const Color(0xff5e6683),
      };
  final custom = studio.subjectColors[subject];
  final tint = studio.subjectColor
      ? custom ??
            Color.alphaBlend(
              accent.withValues(alpha: dark ? .20 : .12),
              scheme.surface,
            )
      : scheme.surfaceContainerLow;
  final ink = !studio.subjectColor
      ? scheme.onSurface
      : custom != null
      ? studioInk(custom)
      : Color.lerp(
          accent,
          dark ? Colors.white : Colors.black,
          dark ? .68 : .18,
        )!;
  return (tint, ink, accent);
}

class StudioDayStrip extends StatelessWidget {
  const StudioDayStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onSelected,
  });
  final List<Map<String, Object?>> days;
  final Object? selected;
  final ValueChanged<Map<String, Object?>> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = InterfaceSettings.instance.studio.colors(
      Theme.of(context).brightness == Brightness.dark,
    );
    final now = DateTime.now();
    final sunday = DateTime(now.year, now.month, now.day - now.weekday % 7);
    final height =
        97 +
        (MediaQuery.textScalerOf(context).scale(1) - 1.4)
                .clamp(0.0, 10.0)
                .toDouble() *
            48;
    final tabs = [
      for (final (index, day) in days.indexed)
        Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              end: index == days.length - 1 ? 0 : 4,
            ),
            child: Material(
              color: day['id'] == selected
                  ? colors['accent']
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelected(day),
                child: SizedBox(
                  height: height,
                  child: Column(
                    children: [
                      const SizedBox(height: 9),
                      Text(
                        '${day['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: day['id'] == selected
                              ? studioInk(colors['accent']!)
                              : colors['fg'],
                        ),
                      ),
                      const SizedBox(height: 13),
                      Text(
                        studioNumber(
                          sunday
                              .add(
                                Duration(
                                  days: (day['position'] as int?) ?? index,
                                ),
                              )
                              .day,
                        ),
                        style: TextStyle(
                          fontSize: 25,
                          height: 1.35,
                          fontWeight: FontWeight.w800,
                          color: day['id'] == selected
                              ? studioInk(colors['accent']!)
                              : colors['fg'],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    return LayoutBuilder(
      builder: (context, bounds) => days.length <= 5
          ? Row(children: tabs)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: 64.0 * days.length,
                child: Row(children: tabs),
              ),
            ),
    );
  }
}

class StudioLessonCard extends StatelessWidget {
  const StudioLessonCard({
    super.key,
    required this.entry,
    required this.number,
    required this.subtitle,
    this.onTap,
    this.onLongPress,
    this.highlighted = false,
    this.action,
  });
  final Map<String, Object?> entry;
  final int number;
  final String subtitle;
  final VoidCallback? onTap, onLongPress;
  final bool highlighted;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final studio = InterfaceSettings.instance.studio;
    final scheme = Theme.of(context).colorScheme;
    final id = (entry['subject_id'] as num?)?.toInt() ?? 1;
    final name = '${entry['subject_name'] ?? 'حصة'}';
    final (symbol, tint, stroke) = studioSubject(id, name);
    final background = highlighted
        ? scheme.primaryContainer
        : studio.subjectColor
        ? studio.subjectColors[id] ?? tint
        : scheme.surface;
    final border = studio.subjectColor
        ? studio.subjectBorders[id] ?? stroke
        : scheme.primary;
    final text = studioInk(background);
    final corners = BorderRadiusDirectional.horizontal(
      start: Radius.circular(studio.radius),
      end: const Radius.circular(4),
    );
    final compact = InterfaceSettings.instance.compact;
    return Row(
      children: [
        SizedBox(
          width: 46,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                studioNumber(entry['start_time'] ?? '—'),
                maxLines: 1,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'الحصة ${studioNumber(number)}',
                maxLines: 1,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: compact ? 64 : 83,
            child: Material(
              color: border,
              borderRadius: corners,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Material(
                  color: background,
                  borderRadius: corners,
                  child: InkWell(
                    borderRadius: corners.resolve(Directionality.of(context)),
                    onTap: onTap,
                    onLongPress: onLongPress,
                    child: Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        studio.padding / 1.4,
                        0,
                        studio.padding,
                        0,
                      ),
                      child: Row(
                        children: [
                          if (studio.icons) ...[
                            Container(
                              width: 33,
                              height: 33,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: .21),
                              ),
                              child: Text(
                                symbol,
                                style: TextStyle(
                                  color: text,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                          ],
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (studio.details) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: text, fontSize: 10),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (action != null)
                            action!
                          else if (onTap != null)
                            Icon(Icons.chevron_left, size: 19, color: text),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
