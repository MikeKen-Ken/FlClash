import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/common/profile_merge.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

String _dayKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

void main() {
  test('filters invalid traffic and loopback proxy nodes', () {
    expect(
      isValidMergeProxyNode(const {'name': '🇭🇰 HK 01', 'server': '1.2.3.4'}),
      isTrue,
    );
    expect(
      isValidMergeProxyNode(const {'name': '剩余流量：100GB', 'server': '1.2.3.4'}),
      isFalse,
    );
    expect(
      isValidMergeProxyNode(const {'name': '套餐到期：2026', 'server': '1.2.3.4'}),
      isFalse,
    );
    expect(
      isValidMergeProxyNode(const {'name': 'Expire: 10d', 'server': '1.2.3.4'}),
      isFalse,
    );
    expect(
      isValidMergeProxyNode(const {'name': 'HK Local', 'server': '127.0.0.1'}),
      isFalse,
    );
  });

  test('ranks sources, drops unknown regions, and deduplicates names', () {
    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    final stats = ConnectivityStatsFile(
      version: 2,
      data: {
        '香港 B': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 20,
              failure: 0,
              delaySum: 1000,
            ),
          },
        ),
        '香港 A': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 1,
              failure: 8,
              delaySum: 40000,
            ),
          },
        ),
      },
    );

    const targetRaw = '''
mixed-port: 7890
proxies: []
proxy-groups:
  - name: "🚀 节点选择"
    type: select
    proxies:
      - DIRECT
''';
    const src1Yaml = '''
proxies:
  - name: "香港 A"
    type: ss
    server: 1.1.1.1
    port: 443
  - name: "香港 B"
    type: ss
    server: 2.2.2.2
    port: 443
  - name: "剩余流量 10GB"
    type: ss
    server: 3.3.3.3
    port: 443
  - name: "Origin Unlisted"
    type: ss
    server: 4.4.4.4
    port: 443
''';
    const src2Yaml = '''
proxies:
  - name: "香港高速"
    type: ss
    server: 5.5.5.5
    port: 443
''';

    final merged = mergeSubscriptionYamls(
      targetYamlRaw: targetRaw,
      sources: const [
        MergeSourceInput(label: 'Sub', rawYaml: src1Yaml),
        MergeSourceInput(label: 'Sub', rawYaml: src2Yaml),
      ],
      stats: stats,
      now: now,
    );

    expect(merged.proxyCount, 3);
    expect(merged.droppedCount, 1);

    final doc = loadPlainYaml(merged.yaml) as Map<String, Object?>;
    final proxies = doc['proxies'] as List<Object?>;
    final names = [for (final item in proxies) (item as Map)['name']];
    expect(names, ['🇭🇰 Sub 01', '🇭🇰 Sub 02', '🇭🇰 Sub 01 #2']);
    expect((proxies[0] as Map)['server'], '2.2.2.2');

    final groups = doc['proxy-groups'] as List<Object?>;
    final nodeGroup = groups.first as Map<String, Object?>;
    expect(nodeGroup['proxies'], names);
  });

  test('plans Local-backup-0/1/2 rotation and deletes excess backups', () {
    final t1 = DateTime(2026, 11, 28, 10, 0);
    final t2 = DateTime(2026, 11, 28, 11, 0);
    final t3 = DateTime(2026, 11, 28, 12, 0);
    final profiles = [
      Profile(
        id: 1,
        type: ProfileType.file,
        label: 'Local-backup-0',
        lastUpdateDate: t1,
        autoUpdateDuration: Duration.zero,
      ),
      Profile(
        id: 2,
        type: ProfileType.file,
        label: 'Local-backup-1',
        lastUpdateDate: t2,
        autoUpdateDuration: Duration.zero,
      ),
      Profile(
        id: 3,
        type: ProfileType.file,
        label: 'Local-backup-2',
        lastUpdateDate: t3,
        autoUpdateDuration: Duration.zero,
      ),
      const Profile(
        id: 4,
        type: ProfileType.file,
        label: 'Main',
        autoUpdateDuration: Duration.zero,
      ),
    ];

    final plan = planLocalBackupRotation(profiles);
    expect(plan.deleteIds, [1]);
    expect(plan.renameTo0Id, 2);
    expect(plan.renameTo1Id, 3);
  });
}
