import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/spill.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/diy_proxies.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReorderCore extends CoreHandlerInterface {
  final List<({String groupName, List<String> proxies})> reordered = [];

  @override
  Future<CoreLifecycleResult> start() async => const CoreLifecycleResult(
    revision: 1,
    outcome: CoreLifecycleOutcome.applied,
  );

  @override
  Future<CoreLifecycleResult> restart() => start();

  @override
  Future<CoreLifecycleResult> stop() => start();

  @override
  Future<CoreLifecycleResult> close() => start();

  @override
  Future<Object?> invokeMethod({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
    CoreResultModel? model,
  }) async {
    if (method == CoreMethod.groupReorder && arguments is Map) {
      reordered.add((
        groupName: arguments['group-name'] as String,
        proxies: List<String>.from(arguments['proxies'] as List),
      ));
    }
    return null;
  }
}

String _dayKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

void main() {
  test('PinnedTapTracker pins, tests delay once, and double-tap unpins', () {
    final tracker = PinnedTapTracker();
    final t0 = DateTime(2026, 11, 28, 12, 0, 0);

    expect(
      tracker.handleTap(
        groupName: 'Auto',
        proxyName: 'HK-01',
        isPinned: false,
        now: t0,
      ),
      PinnedTapOutcome.pin,
    );

    expect(
      tracker.handleTap(
        groupName: 'Auto',
        proxyName: 'HK-01',
        isPinned: true,
        now: t0.add(const Duration(seconds: 1)),
      ),
      PinnedTapOutcome.testDelay,
    );

    expect(
      tracker.handleTap(
        groupName: 'Auto',
        proxyName: 'HK-01',
        isPinned: true,
        now: t0.add(const Duration(seconds: 1, milliseconds: 200)),
      ),
      PinnedTapOutcome.unpin,
    );

    expect(
      tracker.handleTap(
        groupName: 'Auto',
        proxyName: 'HK-01',
        isPinned: true,
        now: t0.add(const Duration(seconds: 3)),
      ),
      PinnedTapOutcome.testDelay,
    );
    expect(
      tracker.handleTap(
        groupName: 'Auto',
        proxyName: 'JP-01',
        isPinned: true,
        now: t0.add(const Duration(seconds: 3, milliseconds: 150)),
      ),
      PinnedTapOutcome.testDelay,
    );
  });

  test('applies connectivity order only to computed groups when enabled', () {
    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    final stats = ConnectivityStatsFile(
      version: 2,
      data: {
        'Good': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 10,
              failure: 0,
              delaySum: 800,
            ),
          },
        ),
        'Slow': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 1,
              failure: 5,
              delaySum: 25200,
            ),
          },
        ),
      },
    );

    const groups = [
      Group(
        type: GroupType.URLTest,
        name: 'Auto',
        all: [Proxy(name: 'Slow', type: 'ss'), Proxy(name: 'Good', type: 'ss')],
      ),
      Group(
        type: GroupType.Selector,
        name: 'Direct',
        all: [
          Proxy(name: 'DIRECT', type: 'Direct'),
          Proxy(name: 'Good', type: 'ss'),
        ],
      ),
    ];

    final unchanged = applyConnectivityOrderToGroups(
      groups,
      stats,
      enabled: false,
      now: now,
    );
    expect(unchanged[0].all.map((p) => p.name).toList(), ['Slow', 'Good']);

    final sorted = applyConnectivityOrderToGroups(
      groups,
      stats,
      enabled: true,
      now: now,
    );
    expect(sorted[0].all.map((p) => p.name).toList(), ['Good', 'Slow']);
    expect(sorted[1].all.map((p) => p.name).toList(), ['DIRECT', 'Good']);
  });

  test('syncs changed computed group order to core RPC', () async {
    final core = _ReorderCore();
    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    final stats = ConnectivityStatsFile(
      version: 2,
      data: {
        'Good': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 10,
              failure: 0,
              delaySum: 800,
            ),
          },
        ),
        'Slow': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 1,
              failure: 5,
              delaySum: 25200,
            ),
          },
        ),
      },
    );

    const groups = [
      Group(
        type: GroupType.Fallback,
        name: 'Auto',
        all: [Proxy(name: 'Slow', type: 'ss'), Proxy(name: 'Good', type: 'ss')],
      ),
      Group(
        type: GroupType.Selector,
        name: 'Manual',
        all: [Proxy(name: 'Slow', type: 'ss'), Proxy(name: 'Good', type: 'ss')],
      ),
    ];

    await syncLiveConnectivityOrderToCore(core, groups, stats, now: now);
    expect(core.reordered, hasLength(1));
    expect(core.reordered.single.groupName, 'Auto');
    expect(core.reordered.single.proxies, ['Good', 'Slow']);
  });

  test('providers persist connectivity sort and region selection', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(connectivitySortEnabledProvider), isFalse);
    await container.read(connectivitySortEnabledProvider.notifier).toggle();
    expect(container.read(connectivitySortEnabledProvider), isTrue);

    container
        .read(selectedRegionByGroupProvider.notifier)
        .toggle('Auto', '🇯🇵');
    expect(container.read(selectedRegionByGroupProvider)['Auto'], '🇯🇵');
    container
        .read(selectedRegionByGroupProvider.notifier)
        .toggle('Auto', '🇯🇵');
    expect(container.read(selectedRegionByGroupProvider)['Auto'], isNull);
  });
}
