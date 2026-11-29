import 'package:fl_clash/common/lan_security.dart';
import 'package:fl_clash/common/session_rules.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/providers/diy_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds overlay YAML with temporary rules and offline mode', () {
    const baseYaml = '''
mode: rule
rules:
  - MATCH,PROXY
''';
    const rules = [
      SessionRule(
        id: 'sr-1',
        ruleType: 'DOMAIN-SUFFIX',
        payload: 'example.com',
        target: 'DIRECT',
      ),
    ];
    const lanPolicy = LanDevicePolicy(
      maxDevices: 2,
      overLimitAction: 'reject',
      blockedDevices: ['192.168.1.99'],
    );

    final out = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: baseYaml,
      rules: rules,
      offlineMode: true,
      lanPolicy: lanPolicy,
    );
    final doc = loadPlainYaml(out) as Map<String, Object?>;
    final cfa = doc['clash-for-android'] as Map<String, Object?>;
    final tempRules = cfa['temporary-rules'] as List<Object?>;
    expect(tempRules, hasLength(1));
    expect((tempRules.single as Map)['payload'], 'example.com');
    expect(cfa['lan-max-devices'], 2);

    final yamlRules = doc['rules'] as List<Object?>;
    expect(yamlRules, [
      'MATCH,REJECT',
      'DOMAIN-SUFFIX,example.com,DIRECT',
      'MATCH,PROXY',
    ]);

    final onlineOut = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: baseYaml,
      rules: rules,
      offlineMode: false,
    );
    final onlineDoc = loadPlainYaml(onlineOut) as Map<String, Object?>;
    final onlineRules = onlineDoc['rules'] as List<Object?>;
    expect(onlineRules, ['DOMAIN-SUFFIX,example.com,DIRECT', 'MATCH,PROXY']);
  });

  test('manages in-memory session rules and offline mode state', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(diySessionProvider.notifier);
    expect(container.read(diySessionProvider).offlineMode, isFalse);

    await notifier.setOfflineMode(true);
    expect(container.read(diySessionProvider).offlineMode, isTrue);

    await notifier.addRule(
      ruleType: 'DOMAIN',
      payload: 'api.example.com',
      target: 'REJECT',
    );
    expect(container.read(diySessionProvider).rules, hasLength(1));
    final ruleId = container.read(diySessionProvider).rules.single.id;

    await notifier.removeRule(ruleId);
    expect(container.read(diySessionProvider).rules, isEmpty);

    await notifier.addRule(
      ruleType: 'IP-CIDR',
      payload: '10.0.0.0/8',
      target: 'DIRECT',
    );
    await notifier.clearRules();
    expect(container.read(diySessionProvider).rules, isEmpty);
  });
}
