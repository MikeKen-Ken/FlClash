import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String _dayKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

void main() {
  test('parses v2 stats JSON and ignores invalid or old versions', () {
    expect(parseConnectivityStatsJson('').data, isEmpty);
    expect(parseConnectivityStatsJson('{"v":1,"data":{"a":{}}}').data, isEmpty);
    expect(parseConnectivityStatsJson('{bad').data, isEmpty);

    final parsed = parseConnectivityStatsJson(
      json.encode({
        'v': 2,
        'data': {
          'HK-01': {
            'days': {
              '2026-11-28': {'s': 5, 'f': 1, 'ds': 5500},
            },
            'ls': 1700000000,
          },
        },
        '_sync': {'deviceId': 'dev-1'},
      }),
    );

    expect(parsed.version, 2);
    expect(parsed.data['HK-01']?.days['2026-11-28']?.success, 5);
    expect(parsed.data['HK-01']?.lastSuccessAt, 1700000000);
    expect(parsed.rawSync, {'deviceId': 'dev-1'});
  });

  test('ranks fast reliable proxies above failing and expired ones', () {
    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    final oldDay = _dayKey(now.subtract(const Duration(days: 35)));

    final stats = ConnectivityStatsFile(
      version: 2,
      data: {
        'FastHK': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 20,
              failure: 0,
              delaySum: 1600,
            ),
          },
        ),
        'FlakyJP': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 2,
              failure: 10,
              delaySum: 50400,
            ),
          },
        ),
        'ExpiredSG': ProxyConnectivityEntry(
          days: {
            oldDay: const DayConnectivityCounts(
              success: 50,
              failure: 0,
              delaySum: 500,
            ),
          },
        ),
      },
    );

    const proxies = [
      Proxy(name: 'FlakyJP', type: 'ss'),
      Proxy(name: 'ExpiredSG', type: 'ss'),
      Proxy(name: 'FastHK', type: 'ss'),
    ];

    final sorted = sortProxiesByConnectivity(
      proxies: proxies,
      stats: stats,
      now: now,
    );
    expect(sorted.map((p) => p.name).toList(), [
      'FastHK',
      'ExpiredSG',
      'FlakyJP',
    ]);
  });

  test('preserves DIRECT first and breaks ties using custom region order', () {
    const proxies = [
      Proxy(name: '🇬🇧 英国 01', type: 'ss'),
      Proxy(name: '🇯🇵 日本 01', type: 'ss'),
      Proxy(name: 'DIRECT', type: 'Direct'),
      Proxy(name: '🇭🇰 香港 01', type: 'ss'),
    ];

    final sorted = sortProxiesByConnectivity(
      proxies: proxies,
      stats: ConnectivityStatsFile.empty,
      preserveDirectFirst: true,
    );
    expect(sorted.map((p) => p.name).toList(), [
      'DIRECT',
      '🇭🇰 香港 01',
      '🇯🇵 日本 01',
      '🇬🇧 英国 01',
    ]);
  });

  test('loads and clears stats file while preserving _sync', () async {
    final tempDir = await Directory.systemTemp.createTemp('connectivity_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    expect((await loadConnectivityStats(tempDir.path)).data, isEmpty);

    final file = File(p.join(tempDir.path, connectivityStatsFileName));
    await file.writeAsString(
      json.encode({
        'v': 2,
        'data': {
          'NodeA': {
            'days': {
              '2026-11-28': {'s': 3, 'f': 0, 'ds': 300},
            },
          },
        },
        '_sync': {'generation': 4},
      }),
    );

    final loaded = await loadConnectivityStats(tempDir.path);
    expect(loaded.data.containsKey('NodeA'), isTrue);

    await clearConnectivityStatsFile(tempDir.path);
    final afterClear = await loadConnectivityStats(tempDir.path);
    expect(afterClear.data, isEmpty);
    expect(afterClear.rawSync, {'generation': 4});
  });
}
