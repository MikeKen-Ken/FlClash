import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tracker_mitm_host.dart';
import 'tracker_texts.dart';

/// What a page lets a connection's menu do to its list.
class TrackerMenuActions {
  final ValueChanged<TrackerInfo>? close;
  final ValueChanged<TrackerInfo>? onlyApp;
  final ValueChanged<TrackerInfo>? hideHost;

  const TrackerMenuActions({this.close, this.onlyApp, this.hideHost});
}

class TrackerMenuScope extends InheritedWidget {
  final TrackerMenuActions actions;

  const TrackerMenuScope({
    super.key,
    required this.actions,
    required super.child,
  });

  static TrackerMenuActions? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrackerMenuScope>()?.actions;

  @override
  bool updateShouldNotify(TrackerMenuScope oldWidget) => false;
}

List<PopupMenuItem> _sessionRuleSubItems(WidgetRef ref, Metadata metadata) {
  PopupMenuItem buildRuleItem(
    String label,
    String ruleType,
    String payload,
    String target,
  ) {
    return PopupMenuItem(
      label: label,
      onPressed: () {
        unawaited(
          ref
              .read(diySessionProvider.notifier)
              .addRule(ruleType: ruleType, payload: payload, target: target),
        );
        dialogs.showBanner(
          'Added session rule: $ruleType,$payload,$target',
          level: BannerLevel.success,
        );
      },
    );
  }

  final host = metadata.host.trim();
  final ip = metadata.destinationIP.trim();
  final process = metadata.process.trim();
  final ipCidr = ip.isEmpty ? '' : (ip.contains(':') ? '$ip/128' : '$ip/32');
  return [
    if (host.isNotEmpty) ...[
      buildRuleItem('Domain → DIRECT ($host)', 'DOMAIN', host, 'DIRECT'),
      buildRuleItem('Domain → PROXY ($host)', 'DOMAIN', host, 'PROXY'),
      buildRuleItem('Domain → REJECT ($host)', 'DOMAIN', host, 'REJECT'),
    ],
    if (ipCidr.isNotEmpty) ...[
      buildRuleItem('IP → DIRECT ($ipCidr)', 'IP-CIDR', ipCidr, 'DIRECT'),
      buildRuleItem('IP → REJECT ($ipCidr)', 'IP-CIDR', ipCidr, 'REJECT'),
    ],
    if (process.isNotEmpty) ...[
      buildRuleItem(
        'Process → DIRECT ($process)',
        'PROCESS-NAME',
        process,
        'DIRECT',
      ),
      buildRuleItem(
        'Process → REJECT ($process)',
        'PROCESS-NAME',
        process,
        'REJECT',
      ),
    ],
  ];
}

/// What the ⋯ at the head of a connection's detail offers.
List<PopupMenuItem> trackerDetailMenuItems(
  BuildContext context,
  WidgetRef ref,
  TrackerInfo trackerInfo,
) {
  final appLocalizations = context.appLocalizations;
  final metadata = trackerInfo.metadata;
  final destination = trackerEndpointText(
    metadata.destinationIP,
    metadata.destinationPort,
  );
  final mitmChange = mitmHostChangeOf(
    appLocalizations,
    metadata,
    ref.read(patchClashConfigProvider).mitm,
  );
  final sessionSubItems = _sessionRuleSubItems(ref, metadata);
  return [
    if (metadata.host.isNotEmpty)
      copyMenuItem(appLocalizations.copyHost, metadata.host),
    if (destination.isNotEmpty)
      copyMenuItem(appLocalizations.copyDestination, destination),
    copyMenuItem(
      appLocalizations.copySummary,
      trackerSummaryText(appLocalizations, trackerInfo),
    ),
    if (sessionSubItems.isNotEmpty)
      PopupMenuItem(
        glyph: AppGlyphs.puzzle,
        label: 'Temporary session rule',
        section: const PopupMenuSection(),
        subItems: sessionSubItems,
      ),
    if (rsFeature && mitmChange != null)
      PopupMenuItem(
        glyph: AppGlyphs.lock,
        label: mitmChange.title,
        section: const PopupMenuSection(),
        onPressed: () => applyMitmHostChange(ref, mitmChange),
      ),
  ];
}
