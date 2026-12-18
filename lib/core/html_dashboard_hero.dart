import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glyphs.dart';
import 'interface_settings.dart';
import 'studio_widgets.dart';

/// Common background for the expanded school header and the compact toolbar.
class SchoolBanner extends StatelessWidget {
  const SchoolBanner({super.key, required this.child, this.joinHeader = true});
  final Widget child;
  final bool joinHeader;

  static LinearGradient gradient(BuildContext context, {bool dock = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = InterfaceSettings.instance.studio.colors(dark)['nav']!;
    final colors = base == const Color(0xff5146d9)
        ? (dark
              ? const [Color(0xff464a96), Color(0xff352f83), Color(0xff272262)]
              : [
                  if (!dock) const Color(0xff7887f5),
                  const Color(0xff6358e7),
                  const Color(0xff483acb),
                ])
        : [
            Color.lerp(base, Colors.white, .12)!,
            base,
            Color.lerp(base, Colors.black, .17)!,
          ];
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.centerRight,
      colors: colors,
    );
  }

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(28);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: gradient(context),
          borderRadius: joinHeader
              ? const BorderRadius.vertical(bottom: radius)
              : const BorderRadius.all(radius),
        ),
        child: Stack(
          children: [
            for (final radius in [125.0, 170.0, 214.0])
              Positioned(
                right: -radius - 94,
                bottom: -radius + 55,
                child: Container(
                  width: radius * 2,
                  height: radius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: radius == 125 ? .095 : .04,
                      ),
                      width: 43,
                    ),
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class HtmlDashboardHero extends StatelessWidget {
  const HtmlDashboardHero({
    super.key,
    required this.onRepair,
    required this.onTimetable,
    this.year,
    this.statistics = const [],
    this.joinHeader = false,
    this.header,
    this.school,
    this.onNavigate,
  });
  final VoidCallback onRepair, onTimetable;
  final String? year, school;
  final Widget? header;
  final ValueChanged<int>? onNavigate;
  final List<(String, int)> statistics;
  final bool joinHeader;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = studioInk(
      InterfaceSettings.instance.studio.colors(dark)['nav']!,
    );
    final muted = ink.withValues(alpha: .84);
    final desktop =
        MediaQuery.sizeOf(context).width > 900 &&
        InterfaceSettings.instance.desktopRail &&
        joinHeader;
    if (desktop)
      return SchoolBanner(
        key: const ValueKey('html-dashboard-hero'),
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Positioned(
              left: 0,
              bottom: 0,
              width: MediaQuery.sizeOf(context).width * .39,
              child: Image.asset(
                'assets/design/school.png',
                fit: BoxFit.contain,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null) header!,
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 34, 36, 26),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerRight,
                    widthFactor: .53,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العام الدراسي ${studioNumber(year ?? '')}',
                          style: TextStyle(fontSize: 14, color: muted),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          school ?? 'مدرستي',
                          style: TextStyle(
                            color: ink,
                            fontSize: 30,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (InterfaceSettings.instance.studio.stats)
                          Padding(
                            padding: const EdgeInsets.only(top: 24),
                            child: Row(
                              children: [
                                for (final (i, stat) in statistics.indexed)
                                  Expanded(
                                    child: InkWell(
                                      onTap: () =>
                                          onNavigate?.call([17, 2, 1][i]),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            backgroundColor: ink.withValues(
                                              alpha: .10,
                                            ),
                                            child: Icon(
                                              [
                                                Glyphs.graduationCap,
                                                Glyphs.usersRound,
                                                Glyphs.bookOpen,
                                              ][i],
                                              color: ink,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: 9),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  studioNumber(stat.$2),
                                                  style: TextStyle(
                                                    color: ink,
                                                    fontSize: 21,
                                                  ),
                                                ),
                                                Text(
                                                  stat.$1,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    return SchoolBanner(
      key: const ValueKey('html-dashboard-hero'),
      joinHeader: joinHeader,
      child: Column(
        children: [
          if (header != null) header!,
          Stack(
            alignment: Alignment.bottomLeft,
            children: [
              Positioned(
                left: 0,
                bottom: 0,
                top: 0,
                child: Image.asset(
                  'assets/design/school.png',
                  height: 95,
                  width: (MediaQuery.sizeOf(context).width * .435).clamp(
                    130,
                    310,
                  ),
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomLeft,
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 94),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 7, 20, 14),
                  child: FractionallySizedBox(
                    widthFactor: 1,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FractionallySizedBox(
                        widthFactor: .535,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (year != null)
                              Row(
                                children: [
                                  Icon(
                                    Glyphs.calendarDays,
                                    color: muted,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        'العام الدراسي ${studioNumber(year!)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: muted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            const SizedBox(height: 7),
                            Text(
                              school?.trim().isNotEmpty == true
                                  ? school!
                                  : 'مدرستي',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (InterfaceSettings.instance.studio.stats &&
              statistics.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Divider(height: 1, color: ink.withValues(alpha: .23)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 15),
              child: Row(
                children: [
                  for (final (i, (label, count)) in statistics.indexed) ...[
                    if (i > 0)
                      Container(
                        height: 42,
                        width: 1,
                        color: ink.withValues(alpha: .21),
                      ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onNavigate?.call(switch (i) {
                          0 => 17,
                          1 => 2,
                          _ => 1,
                        }),
                        child: Column(
                          children: [
                            Text(
                              studioNumber(count),
                              style: TextStyle(
                                height: 1.3,
                                color: ink,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (!joinHeader)
            Wrap(
              children: [
                TextButton(
                  onPressed: onRepair,
                  child: Text(
                    'استكشف الإصلاح الذكي',
                    style: TextStyle(color: ink),
                  ),
                ),
                TextButton(
                  onPressed: onTimetable,
                  child: Text(
                    'فتح الجدول الدراسي',
                    style: TextStyle(color: ink),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
