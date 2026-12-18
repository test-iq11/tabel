import 'package:flutter/material.dart';

import '../../core/interface_settings.dart';
import '../../core/glyphs.dart';
import '../../core/studio_settings.dart';
import '../../core/jadwali_palettes.dart';
import '../../core/jadwali_visuals.dart';
import '../../core/studio_cards.dart';
import '../../core/studio_widgets.dart';
import 'studio_customization.dart';

class AppSettingsPage extends StatelessWidget {
  const AppSettingsPage({
    super.key,
    required this.onHelp,
    required this.onNavigate,
  });

  final VoidCallback onHelp;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: InterfaceSettings.instance,
    builder: (context, _) {
      final ui = InterfaceSettings.instance;
      final theme = Theme.of(context);
      return SingleChildScrollView(
        key: const ValueKey('settings-scroll'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الإعدادات', style: theme.textTheme.titleLarge),
            const SizedBox(height: 20),
            _SettingsPanel(
              title: 'الألوان والمظهر',
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Row(
                    key: const ValueKey('settings-theme'),
                    children: [
                      for (final (mode, label) in const [
                        (ThemeMode.light, 'نهاري'),
                        (ThemeMode.dark, 'ليلي'),
                        (ThemeMode.system, 'حسب الجهاز'),
                      ])
                        Expanded(
                          child: Semantics(
                            selected: mode == ui.themeMode,
                            child: Material(
                              color: mode == ui.themeMode
                                  ? theme.colorScheme.surface
                                  : Colors.transparent,
                              elevation: mode == ui.themeMode ? 1 : 0,
                              shadowColor: Colors.black12,
                              borderRadius: BorderRadius.circular(11),
                              child: InkWell(
                                onTap: () => ui.changeTheme(mode),
                                borderRadius: BorderRadius.circular(11),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                    vertical: 10,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: mode == ui.themeMode
                                            ? theme.colorScheme.primary
                                            : theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final key in [
                        'indigo',
                        'ocean',
                        'emerald',
                        'rose',
                        'slate',
                        'copper',
                      ])
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Tooltip(
                              message: JadwaliPalettes.palettes[key]!.$1,
                              child: Material(
                                color: key == 'indigo'
                                    ? StudioSettings.lightDefaults['nav']
                                    : JadwaliPalettes.palettes[key]!.$2,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  onTap: () => ui.applyPalette(key),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: ui.palette == key
                                        ? const Icon(
                                            Glyphs.check,
                                            size: 18,
                                            color: Colors.white,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const _SettingsDivider(),
                const ExpansionTile(
                  tilePadding: EdgeInsets.symmetric(horizontal: 14),
                  childrenPadding: EdgeInsets.all(12),
                  shape: Border(),
                  collapsedShape: Border(),
                  leading: StudioIcon(Glyphs.palette, tone: StudioTone.rose),
                  title: Text('استوديو المظهر'),
                  subtitle: Text('ألوان الواجهة والمواد والمسافات والحواف'),
                  children: [JadwaliPaletteSelector(), StudioCustomization()],
                ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingsPanel(
              title: 'الخط والحركة',
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'نوع الخط',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        key: ValueKey(ui.studio.font),
                        initialValue: ui.studio.font,
                        isExpanded: true,
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'نوع الخط',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                        items: [
                          for (final entry in StudioSettings.fonts.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                style: TextStyle(fontFamily: entry.key),
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            ui.studio.font = value;
                            ui.save();
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const _SettingsDivider(),
                _FontControls(ui: ui),
                _SettingsDivider(),
                SwitchListTile.adaptive(
                  key: const ValueKey('settings-density'),
                  title: const Text('كثافة مدمجة للجدول'),
                  value: ui.compact,
                  onChanged: (value) {
                    ui.compact = value;
                    ui.design = ui.design.change(
                      'density',
                      value ? 88.0 : 100.0,
                    );
                    ui.save();
                  },
                ),
                const _SettingsDivider(),
                SwitchListTile.adaptive(
                  title: const Text('حركات الانتقال'),
                  value: ui.design.motion,
                  onChanged: ui.setMotion,
                ),
                const _SettingsDivider(),
                SwitchListTile.adaptive(
                  title: const Text('القائمة الجانبية'),
                  subtitle: const Text('على الكمبيوتر'),
                  value: ui.desktopRail,
                  onChanged: (value) {
                    ui.desktopRail = value;
                    ui.save();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsPanel(
              title: 'التطبيق والمساعدة',
              children: [
                ListTile(
                  key: const ValueKey('settings-backups'),
                  leading: const StudioIcon(
                    Glyphs.databaseBackup,
                    tone: StudioTone.green,
                    size: 34,
                  ),
                  title: const Text('النسخ الاحتياطية'),
                  trailing: const Icon(Glyphs.chevronLeft),
                  onTap: () => onNavigate(11),
                ),
                const _SettingsDivider(),
                ListTile(
                  leading: const StudioIcon(
                    Glyphs.circleHelp,
                    tone: StudioTone.gold,
                    size: 34,
                  ),
                  title: const Text('دليل الاستخدام'),
                  trailing: const Icon(Glyphs.chevronLeft),
                  onTap: onHelp,
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTileTheme(
        data: ListTileThemeData(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 11,
          titleTextStyle: theme.textTheme.titleSmall,
          subtitleTextStyle: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 7),
              child: Row(
                children: [
                  Icon(
                    switch (title) {
                      'الخط والحركة' => Icons.title,
                      'الألوان والمظهر' => Glyphs.palette,
                      _ => Glyphs.circleHelp,
                    },
                    size: 19,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  const _SettingsDivider();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, indent: 12, endIndent: 12);
}

class _FontControls extends StatelessWidget {
  const _FontControls({required this.ui});

  final InterfaceSettings ui;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = '${studioNumber((ui.fontScale * 100).round())}٪';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('حجم الخط · $value', style: theme.textTheme.titleSmall),
              TextButton.icon(
                onPressed: () {
                  ui.fontScale = InterfaceSettings.defaultFontScale;
                  ui.save();
                },
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text(
                  'الحجم الافتراضي',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: scheme.primary,
              inactiveTrackColor: scheme.surfaceContainerHighest,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Semantics(
              label: 'حجم الخط',
              child: Slider(
                key: const ValueKey('settings-font-slider'),
                value: ui.fontScale,
                min: .85,
                max: 1.4,
                divisions: 11,
                label: value,
                semanticFormatterCallback: (value) =>
                    '${studioNumber((value * 100).round())}٪',
                onChanged: (value) {
                  ui.fontScale = value;
                  ui.save();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
