import 'dart:convert';

import 'package:fl_clash/core/diy_models.dart';

Map<String, Object?> buildSanitizedNetworkHealthReport({
  required NetworkRecoveryReport status,
  required NetworkRecoveryMetrics metrics,
}) {
  final sanitizedStatus = <String, Object?>{
    'sequence': status.sequence,
    'kind': status.kind,
    'action': status.action,
    'coalesced': status.coalesced,
    'closedConnections': status.closedConnections,
    'resetAdapters': status.resetAdapters,
    'restartRecommended': status.restartRecommended,
    'hasError': status.error.trim().isNotEmpty,
  };
  final sanitizedEvents = <Map<String, Object?>>[
    for (final event in metrics.events)
      {
        'at': event.at.toUtc().toIso8601String(),
        'action': event.action,
        'durationMs': event.durationMs,
      },
  ];
  return {
    'schemaVersion': 1,
    'observedAt': metrics.observedAt.toUtc().toIso8601String(),
    if (metrics.lastTrafficAt != null)
      'lastTrafficAt': metrics.lastTrafficAt!.toUtc().toIso8601String(),
    'trafficVetoes': metrics.trafficVetoes,
    'failedSearches': metrics.failedSearches,
    'switches': metrics.switches,
    'status': sanitizedStatus,
    'events': sanitizedEvents,
  };
}

String encodeSanitizedNetworkHealthJson({
  required NetworkRecoveryReport status,
  required NetworkRecoveryMetrics metrics,
}) {
  final report = buildSanitizedNetworkHealthReport(
    status: status,
    metrics: metrics,
  );
  return const JsonEncoder.withIndent('  ').convert(report);
}

class NetworkRestartCooldownGuard {
  NetworkRestartCooldownGuard({this.cooldown = const Duration(minutes: 5)});

  final Duration cooldown;
  DateTime? _lastRestartAt;

  bool canRestart(DateTime now) {
    final last = _lastRestartAt;
    if (last == null) {
      return true;
    }
    return now.difference(last) >= cooldown;
  }

  void recordRestart(DateTime now) {
    _lastRestartAt = now;
  }
}
