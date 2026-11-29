import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/diy/lan_devices.dart';
import 'package:fl_clash/views/diy/network_health.dart';
import 'package:fl_clash/views/diy/session_rules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdvancedConfigView extends ConsumerWidget {
  const AdvancedConfigView({super.key, this.isAndroid});

  final bool? isAndroid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final items = [
      ListItem.open(
        title: Text(appLocalizations.network),
        leading: const GlyphIcon(AppGlyphs.key),
        widget: BaseScaffold(
          title: appLocalizations.network,
          body: const NetworkListView(),
        ),
      ),
      ListItem.open(
        title: Text(appLocalizations.script),
        leading: const GlyphIcon(AppGlyphs.code),
        widget: const ScriptsView(),
      ),
      ListItem.open(
        title: const Text('LAN devices'),
        leading: const GlyphIcon(AppGlyphs.devices),
        widget: const LanDevicesView(),
      ),
      ListItem.open(
        title: const Text('Network health'),
        leading: const GlyphIcon(AppGlyphs.status),
        widget: const NetworkHealthView(),
      ),
      ListItem.open(
        title: const Text('Session rules'),
        leading: const GlyphIcon(AppGlyphs.rules),
        widget: const SessionRulesView(),
      ),
    ];
    return Scaffold(
      title: appLocalizations.advancedConfig,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [generateSection(items: items, last: true)],
      ),
    );
  }
}
