import 'dart:convert';

import 'package:fl_clash/common/network_health_export.dart';
import 'package:fl_clash/core/diy_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exports strict allowlist without leaking error details', () {
    const status = NetworkRecoveryReport(
      sequence: 9,
      kind: 'dns-failure',
      action: 'dns-reset',
      coalesced: true,
      closedConnections: true,
      resetAdapters: 2,
      restartRecommended: false,
      error: 'secret-proxy.example.com auth token leaked here',
    );
    final metrics = NetworkRecoveryMetrics(
      observedAt: DateTime.utc(2026, 11, 29, 8, 0, 0),
      lastTrafficAt: DateTime.utc(2026, 11, 29, 7, 59, 0),
      trafficVetoes: 2,
      failedSearches: 1,
      switches: 5,
      events: [
        NetworkRecoveryEvent(
          at: DateTime.utc(2026, 11, 29, 7, 58, 0),
          action: 'dns-reset',
          durationMs: 18,
        ),
      ],
    );

    final encoded = encodeSanitizedNetworkHealthJson(
      status: status,
      metrics: metrics,
    );
    expect(encoded.contains('secret-proxy.example.com'), isFalse);
    expect(encoded.contains('token leaked'), isFalse);

    final decoded = json.decode(encoded) as Map<String, Object?>;
    expect(decoded['schemaVersion'], 1);
    expect(decoded['switches'], 5);
    final statusMap = decoded['status'] as Map<String, Object?>;
    expect(statusMap['hasError'], isTrue);
    expect(statusMap.containsKey('error'), isFalse);
  });
}
