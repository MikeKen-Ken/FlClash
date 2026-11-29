import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/diy_models.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/diy/lan_devices.dart';
import 'package:fl_clash/views/diy/network_health.dart';
import 'package:fl_clash/views/diy/session_rules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/core_connections.dart';
import '../helpers/test_app.dart';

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
}
