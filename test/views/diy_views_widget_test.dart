import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/diy_models.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/tracker_menu.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/diy/connectivity_stats.dart';
import 'package:fl_clash/views/diy/lan_devices.dart';
import 'package:fl_clash/views/diy/network_health.dart';
import 'package:fl_clash/views/diy/session_rules.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/region_bar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/core_connections.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _MockCore extends Mock implements CoreHandlerInterface {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer containerFor(
    WidgetTester tester, {
    required _MockCore core,
  }) {
    const size = Size(900, 800);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(CoreController.test(core)),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    return container;
  }

  setUpAll(() {
    registerFallbackValue(
      const TestDelayParams(proxyName: '', testUrl: '', timeout: 5000),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SessionRulesView toggles offline mode and manages rules', (
    tester,
  ) async {
    final core = _MockCore();
    final container = containerFor(tester, core: core);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: SessionRulesView()),
      ),
    );
    await tester.pump();

    expect(find.text('Session rules'), findsOneWidget);
    expect(find.text('No temporary session rules'), findsOneWidget);

    await tester.tap(find.text('Offline mode'));
    await tester.pump();
    expect(container.read(diySessionProvider).offlineMode, isTrue);

    await container
        .read(diySessionProvider.notifier)
        .addRule(
          ruleType: 'DOMAIN',
          payload: 'internal.test',
          target: 'DIRECT',
        );
    await tester.pump();

    expect(find.text('DOMAIN,internal.test,DIRECT'), findsOneWidget);
    await tester.tap(find.text('Clear all temporary rules'));
    await tester.pump();

    expect(container.read(diySessionProvider).rules, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LanDevicesView renders policy presets and device lists', (
    tester,
  ) async {
    final core = _MockCore();
    whenConnections<List<String>>(
      core,
      () async => [
        TrackerInfo(
          id: 't1',
          start: DateTime.utc(2026, 11, 29),
          metadata: const Metadata(sourceIP: '192.168.1.44'),
          chains: const ['DIRECT'],
          rule: 'MATCH',
          rulePayload: '',
        ),
      ],
    );
    final container = containerFor(tester, core: core);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: LanDevicesView()),
      ),
    );
    const delay = Duration(milliseconds: 25);
    final deviceTile = find.text('192.168.1.44');
    for (var i = 0; i < 40 && deviceTile.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(delay));
      await tester.pump();
    }

    expect(find.text('LAN devices'), findsOneWidget);
    expect(find.text('Max LAN devices'), findsOneWidget);
    expect(find.text('192.168.1.44'), findsOneWidget);

    await tester.tap(find.text('192.168.1.44'));
    await tester.pump();
    expect(
      container.read(lanDevicePolicyProvider).blockedDevices,
      contains('192.168.1.44'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('NetworkHealthView renders diagnostics and triggers recovery', (
    tester,
  ) async {
    final core = _MockCore();
    const report = NetworkRecoveryReport(
      sequence: 2,
      kind: 'dns-changed',
      action: 'dns-reset',
      resetAdapters: 1,
    );
    final metrics = NetworkRecoveryMetrics(
      observedAt: DateTime.utc(2026, 11, 29, 8),
      trafficVetoes: 3,
      failedSearches: 1,
      switches: 2,
    );
    when(core.getNetworkStatus).thenAnswer((_) async => report);
    when(core.getNetworkDiagnostics).thenAnswer((_) async => metrics);
    when(
      () => core.recoverNetwork(kind: 'dns-changed', reason: 'manual-ui'),
    ).thenAnswer((_) async => report);

    final container = containerFor(tester, core: core);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: NetworkHealthView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Network health'), findsOneWidget);
    expect(find.text('dns-reset (dns-changed)'), findsOneWidget);
    expect(find.text('Vetoes: 3, Failed: 1, Switches: 2'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Recover DNS changed'), 100);
    await tester.tap(find.text('Recover DNS changed'));
    await tester.pumpAndSettle();
    verify(
      () => core.recoverNetwork(kind: 'dns-changed', reason: 'manual-ui'),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ProfilesView locks Local selection, renders merge checkboxes, host, and website button',
    (tester) async {
      final core = _MockCore();
      final local = Profile.normal(label: 'Local');
      final remoteA = Profile.normal(
        label: 'SubA',
        url: 'https://panel-a.example.com/sub',
      );
      final remoteB = Profile.normal(
        label: 'SubB',
        url: 'https://panel-b.example.com/sub',
      );

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.test(core)),
          profilesProvider.overrideWith(
            () => TestProfiles([local, remoteA, remoteB]),
          ),
          currentProfileIdProvider.overrideWithBuild((_, _) => remoteA.id),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      const size = Size(900, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      container.read(viewSizeProvider.notifier).update((_) => size);

      await container
          .read(diyProfileMetaProvider.notifier)
          .setMeta(
            remoteA.id,
            const DiyProfileMeta(
              homeUrl: 'https://panel-a.example.com/dashboard',
              description: 'Primary airport',
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ProfilesView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(currentProfileIdProvider), local.id);
      expect(find.byType(Checkbox), findsNWidgets(2));
      expect(find.byTooltip('Open website'), findsOneWidget);
      expect(find.text('Primary airport'), findsOneWidget);
      expect(find.text('panel-b.example.com'), findsOneWidget);

      await tester.tap(find.text('SubA'));
      await tester.pump();
      expect(container.read(currentProfileIdProvider), local.id);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ProxiesListView renders ProxyRegionBar and filters by region', (
    tester,
  ) async {
    final core = _MockCore();
    final local = Profile.normal(
      label: 'Local',
    ).copyWith(unfoldSet: {'Auto'}, selectedMap: {'Auto': '🇭🇰 HK 01'});
    const groups = [
      Group(
        type: GroupType.URLTest,
        name: 'Auto',
        hidden: false,
        all: [
          Proxy(name: '🇭🇰 HK 01', type: 'ss'),
          Proxy(name: '🇯🇵 JP 01', type: 'ss'),
        ],
      ),
    ];

    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(CoreController.test(core)),
        profilesProvider.overrideWith(() => TestProfiles([local])),
        currentProfileIdProvider.overrideWithBuild((_, _) => local.id),
        groupsProvider.overrideWithBuild((_, _) => groups),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    const size = Size(900, 800);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).update((_) => size);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ProxiesListView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ProxyRegionBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProxyCard),
        matching: find.text('🇭🇰 HK 01'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ProxyCard),
        matching: find.text('🇯🇵 JP 01'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('🇯🇵').first);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ProxyCard),
        matching: find.text('🇯🇵 JP 01'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ProxyCard),
        matching: find.text('🇭🇰 HK 01'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ConnectivityStatsView renders node scores and edits region priority',
    (tester) async {
      final core = _MockCore();
      final now = DateTime.now();
      final dayKey =
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final stats = ConnectivityStatsFile(
        version: 2,
        data: {
          '🇭🇰 HK Fast': ProxyConnectivityEntry(
            days: {
              dayKey: const DayConnectivityCounts(
                success: 10,
                failure: 1,
                delaySum: 1200,
              ),
            },
          ),
        },
      );

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.test(core)),
          connectivityStatsProvider.overrideWithValue(AsyncData(stats)),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      const size = Size(900, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      container.read(viewSizeProvider.notifier).update((_) => size);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ConnectivityStatsView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connectivity stats & regions'), findsOneWidget);
      expect(find.text('🇭🇰 Hong Kong'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('🇭🇰 HK Fast'), 150);
      expect(find.text('🇭🇰 HK Fast'), findsOneWidget);

      await container.read(customRegionOrderProvider.notifier).moveUp(1);
      await tester.pump();
      expect(container.read(customRegionOrderProvider).first, '🇯🇵');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('trackerDetailMenuItems builds temporary session rule actions', (
    tester,
  ) async {
    final core = _MockCore();
    final container = containerFor(tester, core: core);
    final tracker = TrackerInfo(
      id: 'c1',
      start: DateTime.utc(2026, 11, 29),
      metadata: const Metadata(
        host: 'api.example.com',
        destinationIP: '1.2.3.4',
        process: 'curl.exe',
      ),
      chains: const ['DIRECT'],
      rule: 'MATCH',
      rulePayload: '',
    );

    late List<PopupMenuItem> items;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Consumer(
            builder: (context, ref, _) {
              items = trackerDetailMenuItems(context, ref, tracker);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pump();

    final sessionMenu = items.firstWhere(
      (item) => item.label == 'Temporary session rule',
    );
    expect(sessionMenu.subItems, isNotEmpty);
    final domainDirect = sessionMenu.subItems.firstWhere(
      (sub) => sub.label.startsWith('Domain → DIRECT'),
    );
    domainDirect.onPressed?.call();
    await tester.pump();

    final rules = container.read(diySessionProvider).rules;
    expect(rules, hasLength(1));
    expect(rules.single.clashRuleLine, 'DOMAIN,api.example.com,DIRECT');
  });

  testWidgets(
    'ProfilesView(picker: true) locks Local, shows checkboxes even before Local, and skips empty homeUrl',
    (tester) async {
      final core = _MockCore();
      final remoteBefore = Profile.normal(
        label: 'Before',
        url: 'https://before.example.com/sub',
      );
      final local = Profile.normal(label: 'Local');
      final backup = Profile.normal(label: 'Local-backup-0');

      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.test(core)),
          profilesProvider.overrideWith(
            () => TestProfiles([remoteBefore, local, backup]),
          ),
          currentProfileIdProvider.overrideWithBuild((_, _) => remoteBefore.id),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      const size = Size(900, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      container.read(viewSizeProvider.notifier).update((_) => size);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ProfilesView(picker: true)),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(currentProfileIdProvider), local.id);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.byTooltip('Open website'), findsNothing);

      await tester.tap(find.text('Before'));
      await tester.pump();
      await tester.tap(find.text('Local-backup-0'));
      await tester.pump();
      expect(container.read(currentProfileIdProvider), local.id);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Selector group tests delay when tapping an already-selected proxy',
    (tester) async {
      final core = _MockCore();
      when(() => core.testDelay(any())).thenAnswer(
        (_) async => const Delay(name: 'HK-01', url: defaultTestUrl, value: 88),
      );
      final local = Profile.normal(
        label: 'Local',
      ).copyWith(selectedMap: {'Proxy': 'HK-01'});
      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.test(core)),
          profilesProvider.overrideWith(() => TestProfiles([local])),
          currentProfileIdProvider.overrideWithBuild((_, _) => local.id),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Consumer(
              builder: (context, ref, _) {
                return GestureDetector(
                  onTap: () => selectGroupProxy(
                    ref,
                    groupName: 'Proxy',
                    groupType: GroupType.Selector,
                    proxyName: 'HK-01',
                    proxy: const Proxy(name: 'HK-01', type: 'ss'),
                  ),
                  child: const Text('tap-selector'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap-selector'));
      await tester.pumpAndSettle();
      verify(() => core.testDelay(any())).called(1);
    },
  );
}
