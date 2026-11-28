class NetworkRecoveryReport {
  final int sequence;
  final String kind;
  final String action;
  final bool coalesced;
  final bool closedConnections;
  final int resetAdapters;
  final bool restartRecommended;
  final String error;

  const NetworkRecoveryReport({
    this.sequence = 0,
    this.kind = '',
    this.action = '',
    this.coalesced = false,
    this.closedConnections = false,
    this.resetAdapters = 0,
    this.restartRecommended = false,
    this.error = '',
  });

  factory NetworkRecoveryReport.fromJson(Map<String, dynamic> json) {
    return NetworkRecoveryReport(
      sequence: (json['sequence'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? '',
      action: json['action'] as String? ?? '',
      coalesced: json['coalesced'] as bool? ?? false,
      closedConnections: json['closedConnections'] as bool? ?? false,
      resetAdapters: (json['resetAdapters'] as num?)?.toInt() ?? 0,
      restartRecommended: json['restartRecommended'] as bool? ?? false,
      error: json['error'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'sequence': sequence,
      'kind': kind,
      'action': action,
      'coalesced': coalesced,
      'closedConnections': closedConnections,
      'resetAdapters': resetAdapters,
      'restartRecommended': restartRecommended,
      if (error.isNotEmpty) 'error': error,
    };
  }

  @override
  bool operator ==(Object other) {
    return other is NetworkRecoveryReport &&
        other.sequence == sequence &&
        other.kind == kind &&
        other.action == action &&
        other.coalesced == coalesced &&
        other.closedConnections == closedConnections &&
        other.resetAdapters == resetAdapters &&
        other.restartRecommended == restartRecommended &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(
    sequence,
    kind,
    action,
    coalesced,
    closedConnections,
    resetAdapters,
    restartRecommended,
    error,
  );
}

class NetworkRecoveryEvent {
  final DateTime at;
  final String action;
  final int durationMs;

  const NetworkRecoveryEvent({
    required this.at,
    required this.action,
    required this.durationMs,
  });

  factory NetworkRecoveryEvent.fromJson(Map<String, dynamic> json) {
    return NetworkRecoveryEvent(
      at:
          DateTime.tryParse(json['at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      action: json['action'] as String? ?? '',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'at': at.toUtc().toIso8601String(),
      'action': action,
      'durationMs': durationMs,
    };
  }

  @override
  bool operator ==(Object other) {
    return other is NetworkRecoveryEvent &&
        other.at.toUtc() == at.toUtc() &&
        other.action == action &&
        other.durationMs == durationMs;
  }

  @override
  int get hashCode => Object.hash(at.toUtc(), action, durationMs);
}

class NetworkRecoveryMetrics {
  final DateTime observedAt;
  final DateTime? lastTrafficAt;
  final List<NetworkRecoveryEvent> events;
  final int trafficVetoes;
  final int failedSearches;
  final int switches;

  const NetworkRecoveryMetrics({
    required this.observedAt,
    this.lastTrafficAt,
    this.events = const [],
    this.trafficVetoes = 0,
    this.failedSearches = 0,
    this.switches = 0,
  });

  factory NetworkRecoveryMetrics.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'] as List? ?? const [];
    final parsedEvents = <NetworkRecoveryEvent>[];
    for (final item in rawEvents) {
      if (item is Map) {
        parsedEvents.add(
          NetworkRecoveryEvent.fromJson(Map<String, dynamic>.from(item)),
        );
      }
    }
    final rawLastTraffic = json['lastTrafficAt'] as String?;
    return NetworkRecoveryMetrics(
      observedAt:
          DateTime.tryParse(json['observedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      lastTrafficAt: rawLastTraffic == null
          ? null
          : DateTime.tryParse(rawLastTraffic),
      events: parsedEvents,
      trafficVetoes: (json['trafficVetoes'] as num?)?.toInt() ?? 0,
      failedSearches: (json['failedSearches'] as num?)?.toInt() ?? 0,
      switches: (json['switches'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'observedAt': observedAt.toUtc().toIso8601String(),
      if (lastTrafficAt != null)
        'lastTrafficAt': lastTrafficAt!.toUtc().toIso8601String(),
      'events': [for (final event in events) event.toJson()],
      'trafficVetoes': trafficVetoes,
      'failedSearches': failedSearches,
      'switches': switches,
    };
  }
}
