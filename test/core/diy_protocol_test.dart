import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/diy_models.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/spill.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _DiyRecordingCore extends CoreHandlerInterface {
  final Map<CoreMethod, Object?> calls = {};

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
    calls[method] = arguments;
    final result = switch (method) {
      CoreMethod.proxySelect => {'message': '', 'changed': true},
      CoreMethod.networkStatus || CoreMethod.networkRecover => {
        'sequence': 3,
        'kind': 'dns-changed',
        'action': 'dns-reset',
        'coalesced': false,
        'closedConnections': false,
        'resetAdapters': 2,
        'restartRecommended': false,
      },
      CoreMethod.networkDiagnostics => {
        'observedAt': '2026-11-28T10:00:00Z',
        'lastTrafficAt': '2026-11-28T09:59:55Z',
        'events': [
          {
            'at': '2026-11-28T09:59:50Z',
            'action': 'dns-reset',
            'durationMs': 12,
          },
        ],
        'trafficVetoes': 1,
        'failedSearches': 2,
        'switches': 4,
      },
      _ => null,
    };
    return model == null ? result : model(result);
  }
}

void main() {
  test('core interface handles DIY RPC calls and responses', () async {
    final handler = _DiyRecordingCore();

    final pinned = await handler.forceChangeProxy(
      const ChangeProxyParams(groupName: 'Auto', proxyName: 'HK-01'),
    );
    expect(pinned.changed, isTrue);
    expect(handler.calls[CoreMethod.proxySelect], {
      'group-name': 'Auto',
      'proxy-name': 'HK-01',
      'force': true,
    });

    await handler.reorderGroupProxies(
      groupName: 'Auto',
      proxies: const ['JP-01', 'HK-01'],
    );
    expect(handler.calls[CoreMethod.groupReorder], {
      'group-name': 'Auto',
      'proxies': ['JP-01', 'HK-01'],
    });

    await handler.applyRulesOnly(payload: 'rules:\n  - MATCH,DIRECT\n');
    expect(handler.calls[CoreMethod.rulesApplyOnly], {
      'payload': 'rules:\n  - MATCH,DIRECT\n',
    });

    final status = await handler.getNetworkStatus();
    expect(status.sequence, 3);
    expect(status.action, 'dns-reset');
    expect(status.resetAdapters, 2);

    final recovered = await handler.recoverNetwork(
      kind: 'dns-changed',
      reason: 'test',
    );
    expect(recovered, status);
    expect(handler.calls[CoreMethod.networkRecover], {
      'kind': 'dns-changed',
      'reason': 'test',
    });

    final metrics = await handler.getNetworkDiagnostics();
    expect(metrics.trafficVetoes, 1);
    expect(metrics.failedSearches, 2);
    expect(metrics.switches, 4);
    expect(metrics.events.single.action, 'dns-reset');
    expect(metrics.events.single.durationMs, 12);
    expect(metrics.toJson()['switches'], 4);
  });

  test('network recovery models preserve JSON round-trips', () {
    const report = NetworkRecoveryReport(
      sequence: 7,
      kind: 'route-changed',
      action: 'route-reset',
      coalesced: false,
      closedConnections: true,
      resetAdapters: 3,
      restartRecommended: true,
      error: 'partial reset',
    );
    expect(NetworkRecoveryReport.fromJson(report.toJson()), report);
    expect(
      report.hashCode,
      NetworkRecoveryReport.fromJson(report.toJson()).hashCode,
    );

    final event = NetworkRecoveryEvent(
      at: DateTime.utc(2026, 11, 28, 12, 0, 0),
      action: 'switch',
      durationMs: 25,
    );
    expect(NetworkRecoveryEvent.fromJson(event.toJson()), event);
    expect(
      event.hashCode,
      NetworkRecoveryEvent.fromJson(event.toJson()).hashCode,
    );
  });
}
