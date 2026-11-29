const diyProfileMetaPrefKey = 'diy.profiles.meta';

enum ProfileFetchProxyMode {
  auto,
  direct,
  clash;

  String get label => switch (this) {
    ProfileFetchProxyMode.auto => 'Auto',
    ProfileFetchProxyMode.direct => 'Direct',
    ProfileFetchProxyMode.clash => 'Clash proxy',
  };

  static ProfileFetchProxyMode fromStorage(Object? raw) {
    if (raw is String) {
      for (final mode in values) {
        if (mode.name == raw) return mode;
      }
    }
    return ProfileFetchProxyMode.auto;
  }
}

class DiyProfileMeta {
  final String homeUrl;
  final String description;
  final String userAgent;
  final int? timeoutSeconds;
  final ProfileFetchProxyMode proxyMode;
  final bool acceptInvalidCerts;

  const DiyProfileMeta({
    this.homeUrl = '',
    this.description = '',
    this.userAgent = '',
    this.timeoutSeconds,
    this.proxyMode = ProfileFetchProxyMode.auto,
    this.acceptInvalidCerts = false,
  });

  bool get isEmpty =>
      homeUrl.trim().isEmpty &&
      description.trim().isEmpty &&
      userAgent.trim().isEmpty &&
      (timeoutSeconds == null || timeoutSeconds! <= 0) &&
      proxyMode == ProfileFetchProxyMode.auto &&
      !acceptInvalidCerts;

  DiyProfileMeta copyWith({
    String? homeUrl,
    String? description,
    String? userAgent,
    int? Function()? timeoutSeconds,
    ProfileFetchProxyMode? proxyMode,
    bool? acceptInvalidCerts,
  }) {
    return DiyProfileMeta(
      homeUrl: homeUrl ?? this.homeUrl,
      description: description ?? this.description,
      userAgent: userAgent ?? this.userAgent,
      timeoutSeconds: timeoutSeconds != null
          ? timeoutSeconds()
          : this.timeoutSeconds,
      proxyMode: proxyMode ?? this.proxyMode,
      acceptInvalidCerts: acceptInvalidCerts ?? this.acceptInvalidCerts,
    );
  }

  Map<String, Object?> toJson() {
    return {
      if (homeUrl.trim().isNotEmpty) 'homeUrl': homeUrl.trim(),
      if (description.trim().isNotEmpty) 'description': description.trim(),
      if (userAgent.trim().isNotEmpty) 'userAgent': userAgent.trim(),
      if (timeoutSeconds != null && timeoutSeconds! > 0)
        'timeoutSeconds': timeoutSeconds,
      if (proxyMode != ProfileFetchProxyMode.auto) 'proxyMode': proxyMode.name,
      if (acceptInvalidCerts) 'acceptInvalidCerts': true,
    };
  }

  factory DiyProfileMeta.fromJson(Map<String, Object?> json) {
    final rawTimeout = json['timeoutSeconds'];
    final parsedTimeout = rawTimeout is num ? rawTimeout.toInt() : null;
    return DiyProfileMeta(
      homeUrl: (json['homeUrl'] as String? ?? '').trim(),
      description: (json['description'] as String? ?? '').trim(),
      userAgent: (json['userAgent'] as String? ?? '').trim(),
      timeoutSeconds: parsedTimeout != null && parsedTimeout > 0
          ? parsedTimeout
          : null,
      proxyMode: ProfileFetchProxyMode.fromStorage(json['proxyMode']),
      acceptInvalidCerts: json['acceptInvalidCerts'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DiyProfileMeta &&
            other.homeUrl == homeUrl &&
            other.description == description &&
            other.userAgent == userAgent &&
            other.timeoutSeconds == timeoutSeconds &&
            other.proxyMode == proxyMode &&
            other.acceptInvalidCerts == acceptInvalidCerts;
  }

  @override
  int get hashCode => Object.hash(
    homeUrl,
    description,
    userAgent,
    timeoutSeconds,
    proxyMode,
    acceptInvalidCerts,
  );
}

/// Validates and normalizes a subscription dashboard URL (`http` / `https`).
String? normalizeSubscriptionHomeUrl(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null) {
    return null;
  }
  final scheme = uri.scheme.toLowerCase();
  if ((scheme != 'http' && scheme != 'https') || uri.host.isEmpty) {
    return null;
  }
  return uri.toString();
}

/// Extracts the remote host from a subscription URL for compact card display.
String? extractProfileHost(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) {
    return null;
  }
  return uri.host;
}

const diyProfileActivationPrefKey = 'diy.profiles.activationState';

enum ProfileActivationPhase {
  idle,
  downloadFailed,
  downloadedPendingActivation,
  activated,
  activationFailed;

  static ProfileActivationPhase fromStorage(Object? raw) {
    if (raw is String) {
      for (final phase in values) {
        if (phase.name == raw) return phase;
      }
    }
    return ProfileActivationPhase.idle;
  }
}

class ProfileActivationRecord {
  final ProfileActivationPhase phase;
  final int? lastActivatedAtMs;
  final String lastError;

  const ProfileActivationRecord({
    this.phase = ProfileActivationPhase.idle,
    this.lastActivatedAtMs,
    this.lastError = '',
  });

  bool get isEmpty =>
      phase == ProfileActivationPhase.idle &&
      lastActivatedAtMs == null &&
      lastError.trim().isEmpty;

  bool get canRetryActivate =>
      phase == ProfileActivationPhase.activationFailed ||
      phase == ProfileActivationPhase.downloadedPendingActivation;

  String? statusLabel() {
    switch (phase) {
      case ProfileActivationPhase.downloadFailed:
        return lastError.isNotEmpty
            ? 'Download failed: $lastError'
            : 'Download failed';
      case ProfileActivationPhase.downloadedPendingActivation:
        return 'Downloaded · pending activation';
      case ProfileActivationPhase.activationFailed:
        return lastError.isNotEmpty
            ? 'Activation failed: $lastError'
            : 'Activation failed';
      case ProfileActivationPhase.activated:
      case ProfileActivationPhase.idle:
        final ms = lastActivatedAtMs;
        if (ms == null || ms <= 0) return null;
        final dt = DateTime.fromMillisecondsSinceEpoch(ms);
        final mm = dt.month.toString().padLeft(2, '0');
        final dd = dt.day.toString().padLeft(2, '0');
        final hh = dt.hour.toString().padLeft(2, '0');
        final min = dt.minute.toString().padLeft(2, '0');
        return 'Activated $mm-$dd $hh:$min';
    }
  }

  Map<String, Object?> toJson() => {
    'phase': phase.name,
    if (lastActivatedAtMs != null && lastActivatedAtMs! > 0)
      'lastActivatedAtMs': lastActivatedAtMs,
    if (lastError.trim().isNotEmpty) 'lastError': lastError.trim(),
  };

  factory ProfileActivationRecord.fromJson(Map<String, Object?> json) {
    final rawMs = json['lastActivatedAtMs'];
    final parsedMs = rawMs is num ? rawMs.toInt() : null;
    return ProfileActivationRecord(
      phase: ProfileActivationPhase.fromStorage(json['phase']),
      lastActivatedAtMs: parsedMs != null && parsedMs > 0 ? parsedMs : null,
      lastError: (json['lastError'] as String? ?? '').trim(),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ProfileActivationRecord &&
            other.phase == phase &&
            other.lastActivatedAtMs == lastActivatedAtMs &&
            other.lastError == lastError;
  }

  @override
  int get hashCode => Object.hash(phase, lastActivatedAtMs, lastError);
}
