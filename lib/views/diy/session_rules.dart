import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SessionRulesView extends ConsumerStatefulWidget {
  const SessionRulesView({super.key});

  @override
  ConsumerState<SessionRulesView> createState() => _SessionRulesViewState();
}

class _SessionRulesViewState extends ConsumerState<SessionRulesView> {
  String _ruleType = supportedSessionRuleTypes[1];
  String _target = defaultSessionRuleTargets[0];

  Future<void> _applyNow() async {
    try {
      await ref.read(diySessionProvider.notifier).applyHotRules();
      dialogs.showBanner('Session rules applied', level: BannerLevel.success);
    } catch (_) {
      dialogs.showBanner('Failed to apply rules', level: BannerLevel.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(diySessionProvider);
    final notifier = ref.read(diySessionProvider.notifier);
    return Scaffold(
      title: 'Session rules',
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: 'Mode',
            items: [
              ListItem.checkbox(
                title: const Text('Offline mode'),
                subtitle: const Text('Reject all traffic immediately'),
                value: session.offlineMode,
                onChanged: (value) {
                  unawaited(notifier.setOfflineMode(value == true));
                },
              ),
              ListItem.checkbox(
                title: const Text('Block Ads'),
                subtitle: const Text('Toggle RULE-SET,ads,REJECT'),
                value: session.adsBlockEnabled,
                onChanged: (value) {
                  unawaited(notifier.setAdsBlockEnabled(value == true));
                },
              ),
            ],
          ),
          generateSection(
            title: 'Add temporary rule',
            items: [
              ListItem<String>.options(
                title: const Text('Rule type'),
                subtitle: Text(_ruleType),
                options: supportedSessionRuleTypes,
                value: _ruleType,
                textBuilder: (item) => item,
                onChanged: (value) {
                  setState(() {
                    _ruleType = value;
                  });
                },
              ),
              ListItem<String>.options(
                title: const Text('Target'),
                subtitle: Text(_target),
                options: defaultSessionRuleTargets,
                value: _target,
                textBuilder: (item) => item,
                onChanged: (value) {
                  setState(() {
                    _target = value;
                  });
                },
              ),
              ListItem.input(
                title: const Text('Add rule payload'),
                subtitle: const Text('Example: example.com or 1.2.3.4/32'),
                dialogTitle: 'Rule payload',
                value: '',
                onChanged: (value) {
                  if (value == null || value.trim().isEmpty) return;
                  unawaited(
                    notifier.addRule(
                      ruleType: _ruleType,
                      payload: value,
                      target: _target,
                    ),
                  );
                },
              ),
              ListItem(
                title: const Text('Apply session rules'),
                onTap: () {
                  unawaited(_applyNow());
                },
              ),
              if (session.rules.isNotEmpty)
                ListItem(
                  title: const Text('Clear all temporary rules'),
                  onTap: () {
                    unawaited(notifier.clearRules());
                  },
                ),
            ],
          ),
          generateSection(
            title: 'Active rules (${session.rules.length})',
            items: [
              if (session.rules.isEmpty)
                const ListItem(title: Text('No temporary session rules'))
              else
                for (final rule in session.rules)
                  ListItem(
                    title: Text(rule.clashRuleLine),
                    subtitle: const Text('Tap to remove'),
                    onTap: () {
                      unawaited(notifier.removeRule(rule.id));
                    },
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
