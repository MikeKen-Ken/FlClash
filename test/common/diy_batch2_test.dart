import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Ads Block session overlay', () {
    const baseYaml = '''
mode: rule
dns:
  enable: true
  nameserver-policy:
    "rule-set:ads": rcode://success
    "geosite:cn": 223.5.5.5
rules:
  - RULE-SET,ads,REJECT
  - MATCH,DIRECT
''';

    test('preserves RULE-SET,ads,REJECT and dns policy when enabled', () {
      final out = buildSessionRulesOverlayYaml(
        baseRuntimeYaml: baseYaml,
        rules: const [],
        offlineMode: false,
        adsBlockEnabled: true,
      );
      final doc = loadPlainYaml(out) as Map<String, Object?>;
      final rules = (doc['rules'] as List).cast<String>();
      expect(rules, contains(proxyAdsRuleLine));
      final dns = doc['dns'] as Map<String, Object?>;
      final policy = dns['nameserver-policy'] as Map<String, Object?>;
      expect(policy.containsKey(proxyAdsNameserverKey), isTrue);
    });

    test('strips RULE-SET,ads,REJECT and dns policy when disabled', () {
      final out = buildSessionRulesOverlayYaml(
        baseRuntimeYaml: baseYaml,
        rules: const [],
        offlineMode: false,
        adsBlockEnabled: false,
      );
      final doc = loadPlainYaml(out) as Map<String, Object?>;
      final rules = (doc['rules'] as List).cast<String>();
      expect(rules, isNot(contains(proxyAdsRuleLine)));
      expect(rules, contains('MATCH,DIRECT'));
      final dns = doc['dns'] as Map<String, Object?>;
      final policy = dns['nameserver-policy'] as Map<String, Object?>;
      expect(policy.containsKey(proxyAdsNameserverKey), isFalse);
      expect(policy['geosite:cn'], '223.5.5.5');
    });
  });

  group('Custom region priority in merge', () {
    test('normalizeCustomRegionOrder deduplicates and falls back cleanly', () {
      expect(normalizeCustomRegionOrder(['  🇯🇵  ', '🇭🇰', '🇯🇵', '']), [
        '🇯🇵',
        '🇭🇰',
      ]);
      expect(normalizeCustomRegionOrder(const []), defaultCustomProxyOrder);
    });

    test('mergeSubscriptionYamls respects customRegionOrder', () {
      const target = '''
proxies: []
proxy-groups:
  - name: "🚀 节点选择"
    type: select
    proxies: []
''';
      const source = '''
proxies:
  - {name: "香港 01", type: ss, server: 1.1.1.1, port: 443}
  - {name: "日本 01", type: ss, server: 2.2.2.2, port: 443}
''';
      final merged = mergeSubscriptionYamls(
        targetYamlRaw: target,
        sources: const [MergeSourceInput(label: 'Sub', rawYaml: source)],
        stats: ConnectivityStatsFile.empty,
        customRegionOrder: const ['🇯🇵', '🇭🇰'],
      );
      final doc = loadPlainYaml(merged.yaml) as Map<String, Object?>;
      final proxies = doc['proxies'] as List<Object?>;
      expect(
        [for (final p in proxies) (p as Map)['name']],
        ['🇯🇵 Sub 01', '🇭🇰 Sub 01'],
      );
    });
  });

  group('Background monitor helpers', () {
    test('resolveActiveLeafProxy resolves nested hops and guards cycles', () {
      const leaf = Proxy(name: '🇯🇵 Tokyo 01', type: 'ss');
      const groups = [
        Group(
          type: GroupType.Selector,
          name: 'Proxy',
          all: [Proxy(name: 'Auto', type: 'URLTest')],
        ),
        Group(
          type: GroupType.URLTest,
          name: 'Auto',
          now: '🇯🇵 Tokyo 01',
          testUrl: 'https://cp.cloudflare.com/generate_204',
          all: [leaf],
        ),
      ];
      final resolved = resolveActiveLeafProxy(groups, const {'Proxy': 'Auto'});
      expect(resolved?.proxy.name, '🇯🇵 Tokyo 01');
      expect(resolved?.testUrl, 'https://cp.cloudflare.com/generate_204');

      const cyclic = [
        Group(
          type: GroupType.Selector,
          name: 'A',
          all: [Proxy(name: 'B', type: 'Selector')],
        ),
        Group(
          type: GroupType.Selector,
          name: 'B',
          all: [Proxy(name: 'A', type: 'Selector')],
        ),
      ];
      expect(
        resolveActiveLeafProxy(cyclic, const {'A': 'B', 'B': 'A'}),
        isNull,
      );
    });

    test(
      'detectFallbackSwitches reports only unpinned computed group switches',
      () {
        const prev = [
          Group(type: GroupType.Fallback, name: 'Auto', now: 'HK-01'),
          Group(type: GroupType.URLTest, name: 'Pinned', now: 'JP-01'),
          Group(type: GroupType.Selector, name: 'Manual', now: 'SG-01'),
        ];
        const next = [
          Group(type: GroupType.Fallback, name: 'Auto', now: 'HK-02'),
          Group(type: GroupType.URLTest, name: 'Pinned', now: 'JP-02'),
          Group(type: GroupType.Selector, name: 'Manual', now: 'SG-02'),
        ];
        final switches = detectFallbackSwitches(
          previousGroups: prev,
          nextGroups: next,
          selectedMap: const {'Pinned': 'JP-01'},
        );
        expect(switches, hasLength(1));
        expect(switches.single.groupName, 'Auto');
        expect(switches.single.fromProxy, 'HK-01');
        expect(switches.single.toProxy, 'HK-02');
      },
    );
  });

  group('NetworkRestartCooldownGuard', () {
    test('enforces 5-minute cooldown between fallback restarts', () {
      final guard = NetworkRestartCooldownGuard();
      final t0 = DateTime.utc(2026, 11, 29, 10, 0);
      expect(guard.canRestart(t0), isTrue);
      guard.recordRestart(t0);
      expect(guard.canRestart(t0.add(const Duration(minutes: 4))), isFalse);
      expect(guard.canRestart(t0.add(const Duration(minutes: 5))), isTrue);
    });
  });

  group('DiyBackupPreferences', () {
    test('exports and restores diy.* SharedPreferences cleanly', () async {
      SharedPreferences.setMockInitialValues({
        mergeInclusionPrefKey: '{"1":true}',
        diyProfileMetaPrefKey: '{"1":{"homeUrl":"https://panel.example.com"}}',
        globalUpdateEnabledPrefKey: true,
        globalUpdateHoursPrefKey: 24,
        delayConcurrencyPrefKey: 150,
        'diy.connectivitySortEnabled': true,
      });

      final exported = await DiyBackupPreferences.exportFromPrefs();
      expect(exported[mergeInclusionPrefKey], '{"1":true}');
      expect(exported[globalUpdateEnabledPrefKey], isTrue);
      expect(exported[delayConcurrencyPrefKey], 150);

      SharedPreferences.setMockInitialValues({});
      await DiyBackupPreferences.restoreToPrefs(exported);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(mergeInclusionPrefKey), '{"1":true}');
      expect(prefs.getBool(globalUpdateEnabledPrefKey), isTrue);
      expect(prefs.getInt(delayConcurrencyPrefKey), 150);
      expect(prefs.getBool('diy.connectivitySortEnabled'), isTrue);
    });
  });

  group('DiyMonitorGuard', () {
    test('suppresses fallback alerts for 60s after mode switch', () {
      DiyMonitorGuard.resetForTest();
      final t0 = DateTime.utc(2026, 11, 29, 12, 0);
      expect(DiyMonitorGuard.isSuppressed(now: t0), isFalse);
      DiyMonitorGuard.markModeChanged(now: t0);
      expect(
        DiyMonitorGuard.isSuppressed(now: t0.add(const Duration(seconds: 30))),
        isTrue,
      );
      expect(
        DiyMonitorGuard.isSuppressed(now: t0.add(const Duration(seconds: 60))),
        isFalse,
      );
    });
  });
}
