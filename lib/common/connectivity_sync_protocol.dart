import 'dart:math' as math;

import 'package:fl_clash/common/connectivity_stats.dart';

const connectivitySyncProtocolVersion = 2;
const connectivityStatsStoreVersion = 2;
const connectivitySyncSlotCount = 2;
const connectivitySyncMaxDevices = 32;
const connectivitySyncMaxFiles =
    connectivitySyncMaxDevices * connectivitySyncSlotCount;
const connectivitySyncMaxSnapshotBytes = 2 * 1024 * 1024;
const connectivitySyncMaxResetEntries = 4096;
const connectivitySyncMaxSafeCount = 9007199254740991;
const connectivitySyncRemoteRoot = 'clash-connectivity-sync';
const connectivitySyncRemoteVersionDir = 'clash-connectivity-sync/v2';
const connectivitySyncRemoteDevicesDir = 'clash-connectivity-sync/v2/devices';
const connectivitySyncStateFileName = 'connectivity-sync-state.json';

final _deviceIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
const _deviceIdAlphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';

bool isValidSyncDeviceId(String value) => _deviceIdPattern.hasMatch(value);

String generateSyncDeviceId([math.Random? random]) {
  final rng = random ?? math.Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 24; i++) {
    buffer.write(_deviceIdAlphabet[rng.nextInt(_deviceIdAlphabet.length)]);
  }
  return buffer.toString();
}

String snapshotFileName(String deviceId, int slot) => '$deviceId-$slot.json';

class ResetGeneration implements Comparable<ResetGeneration> {
  final int counter;
  final String deviceId;

  const ResetGeneration({this.counter = 0, this.deviceId = ''});

  static const absent = ResetGeneration();

  bool get isAbsent => counter == 0 && deviceId.isEmpty;

  factory ResetGeneration.fromJson(Map<String, dynamic> json) {
    return ResetGeneration(
      counter: (json['counter'] as num?)?.toInt() ?? 0,
      deviceId: json['deviceId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {'counter': counter, 'deviceId': deviceId};
  }

  @override
  int compareTo(ResetGeneration other) {
    final counterCmp = counter.compareTo(other.counter);
    if (counterCmp != 0) return counterCmp;
    return deviceId.compareTo(other.deviceId);
  }

  @override
  bool operator ==(Object other) {
    return other is ResetGeneration &&
        other.counter == counter &&
        other.deviceId == deviceId;
  }

  @override
  int get hashCode => Object.hash(counter, deviceId);
}

typedef ResetWatermarks = Map<String, ResetGeneration>;
typedef StatsDataMap = Map<String, ProxyConnectivityEntry>;

class RemoteSnapshotRef {
  final String deviceId;
  final int slot;

  const RemoteSnapshotRef({required this.deviceId, required this.slot});

  @override
  bool operator ==(Object other) {
    return other is RemoteSnapshotRef &&
        other.deviceId == deviceId &&
        other.slot == slot;
  }

  @override
  int get hashCode => Object.hash(deviceId, slot);
}

ResetWatermarks _parseWatermarks(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, ResetGeneration>{};
  for (final entry in raw.entries) {
    if (entry.key is String && entry.value is Map) {
      result[entry.key as String] = ResetGeneration.fromJson(
        Map<String, dynamic>.from(entry.value as Map),
      );
    }
  }
  return result;
}

StatsDataMap _parseStatsDataMap(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, ProxyConnectivityEntry>{};
  for (final entry in raw.entries) {
    if (entry.key is String && entry.value is Map) {
      result[entry.key as String] = ProxyConnectivityEntry.fromJson(
        Map<String, dynamic>.from(entry.value as Map),
      );
    }
  }
  return result;
}

Map<String, dynamic> _encodeStatsDataMap(StatsDataMap data) {
  return {for (final entry in data.entries) entry.key: entry.value.toJson()};
}

Map<String, dynamic> _encodeWatermarks(ResetWatermarks watermarks) {
  return {
    for (final entry in watermarks.entries) entry.key: entry.value.toJson(),
  };
}

class DeviceSnapshot {
  final int v;
  final String deviceId;
  final int revision;
  final int slot;
  final int updatedAt;
  final ResetWatermarks resets;
  final ResetWatermarks generations;
  final StatsDataMap data;
  final ResetGeneration clearAll;
  final String deviceName;

  const DeviceSnapshot({
    required this.v,
    required this.deviceId,
    required this.revision,
    required this.slot,
    required this.updatedAt,
    required this.resets,
    required this.generations,
    required this.data,
    this.clearAll = ResetGeneration.absent,
    this.deviceName = '',
  });

  factory DeviceSnapshot.fromJson(Map<String, dynamic> json) {
    final clearAllRaw = json['clearAll'];
    return DeviceSnapshot(
      v: (json['v'] as num?)?.toInt() ?? 0,
      deviceId: json['deviceId'] as String? ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      slot: (json['slot'] as num?)?.toInt() ?? -1,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      resets: Map<String, ResetGeneration>.from(
        _parseWatermarks(json['resets']),
      ),
      generations: Map<String, ResetGeneration>.from(
        _parseWatermarks(json['generations']),
      ),
      data: Map<String, ProxyConnectivityEntry>.from(
        _parseStatsDataMap(json['data']),
      ),
      clearAll: clearAllRaw is Map
          ? ResetGeneration.fromJson(Map<String, dynamic>.from(clearAllRaw))
          : ResetGeneration.absent,
      deviceName: json['deviceName'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'v': v,
      'deviceId': deviceId,
      'revision': revision,
      'slot': slot,
      'updatedAt': updatedAt,
      'resets': _encodeWatermarks(resets),
      'generations': _encodeWatermarks(generations),
      'data': _encodeStatsDataMap(data),
      if (!clearAll.isAbsent) 'clearAll': clearAll.toJson(),
      if (deviceName.isNotEmpty) 'deviceName': deviceName,
    };
  }
}

class LocalSyncMetadata {
  final StatsDataMap lastOthers;
  final ResetWatermarks resetWatermarks;
  final ResetGeneration clearAll;

  const LocalSyncMetadata({
    this.lastOthers = const {},
    this.resetWatermarks = const {},
    this.clearAll = ResetGeneration.absent,
  });

  factory LocalSyncMetadata.fromRaw(Object? raw) {
    if (raw is! Map) return const LocalSyncMetadata();
    final json = Map<String, dynamic>.from(raw);
    final clearAllRaw = json['clearAll'];
    return LocalSyncMetadata(
      lastOthers: _parseStatsDataMap(json['lastOthers']),
      resetWatermarks: _parseWatermarks(json['resetWatermarks']),
      clearAll: clearAllRaw is Map
          ? ResetGeneration.fromJson(Map<String, dynamic>.from(clearAllRaw))
          : ResetGeneration.absent,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'lastOthers': _encodeStatsDataMap(lastOthers),
      if (resetWatermarks.isNotEmpty)
        'resetWatermarks': _encodeWatermarks(resetWatermarks),
      if (!clearAll.isAbsent) 'clearAll': clearAll.toJson(),
    };
  }
}

class ConnectivitySyncState {
  final int v;
  final String deviceId;
  final int revision;
  final StatsDataMap lastOthers;
  final ResetWatermarks resets;
  final ResetGeneration clearAll;
  final int lastSyncAt;

  const ConnectivitySyncState({
    this.v = connectivitySyncProtocolVersion,
    required this.deviceId,
    this.revision = 0,
    this.lastOthers = const {},
    this.resets = const {},
    this.clearAll = ResetGeneration.absent,
    this.lastSyncAt = 0,
  });

  factory ConnectivitySyncState.fromJson(Map<String, dynamic> json) {
    final clearAllRaw = json['clearAll'];
    return ConnectivitySyncState(
      v: (json['v'] as num?)?.toInt() ?? 0,
      deviceId: json['deviceId'] as String? ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      lastOthers: _parseStatsDataMap(json['lastOthers']),
      resets: _parseWatermarks(json['resets']),
      clearAll: clearAllRaw is Map
          ? ResetGeneration.fromJson(Map<String, dynamic>.from(clearAllRaw))
          : ResetGeneration.absent,
      lastSyncAt: (json['lastSyncAt'] as num?)?.toInt() ?? 0,
    );
  }

  ConnectivitySyncState copyWith({
    int? revision,
    StatsDataMap? lastOthers,
    ResetWatermarks? resets,
    ResetGeneration? clearAll,
    int? lastSyncAt,
  }) {
    return ConnectivitySyncState(
      v: connectivitySyncProtocolVersion,
      deviceId: deviceId,
      revision: revision ?? this.revision,
      lastOthers: lastOthers ?? this.lastOthers,
      resets: resets ?? this.resets,
      clearAll: clearAll ?? this.clearAll,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'v': v,
      'deviceId': deviceId,
      'revision': revision,
      'lastOthers': _encodeStatsDataMap(lastOthers),
      'resets': _encodeWatermarks(resets),
      if (!clearAll.isAbsent) 'clearAll': clearAll.toJson(),
      'lastSyncAt': lastSyncAt,
    };
  }
}

ResetWatermarks sanitizeResetWatermarks(ResetWatermarks input) {
  if (input.length > connectivitySyncMaxResetEntries) {
    throw const FormatException('too many connectivity reset watermarks');
  }
  final result = <String, ResetGeneration>{};
  for (final entry in input.entries) {
    final name = entry.key;
    final gen = entry.value;
    if (name.isEmpty ||
        gen.counter <= 0 ||
        gen.counter > connectivitySyncMaxSafeCount ||
        !isValidSyncDeviceId(gen.deviceId)) {
      throw const FormatException('invalid connectivity reset watermark');
    }
    result[name] = gen;
  }
  return result;
}

ResetGeneration sanitizeClearAll(ResetGeneration value) {
  if (value.isAbsent) return ResetGeneration.absent;
  if (value.counter <= 0 ||
      value.counter > connectivitySyncMaxSafeCount ||
      !isValidSyncDeviceId(value.deviceId)) {
    throw const FormatException('invalid connectivity clear-all generation');
  }
  return value;
}

ResetWatermarks mergeResetWatermarks(Iterable<ResetWatermarks> parts) {
  final merged = <String, ResetGeneration>{};
  for (final part in parts) {
    final sanitized = sanitizeResetWatermarks(part);
    for (final entry in sanitized.entries) {
      final current = merged[entry.key];
      if (current == null || entry.value.compareTo(current) > 0) {
        merged[entry.key] = entry.value;
      }
    }
  }
  if (merged.length > connectivitySyncMaxResetEntries) {
    throw const FormatException('too many connectivity reset watermarks');
  }
  return merged;
}

ResetGeneration mergeClearAll(Iterable<ResetGeneration> parts) {
  var best = ResetGeneration.absent;
  for (final part in parts) {
    final gen = sanitizeClearAll(part);
    if (gen.compareTo(best) > 0) {
      best = gen;
    }
  }
  return best;
}

ResetWatermarks advanceResetWatermarks(
  ResetWatermarks current,
  Iterable<String> names,
  String deviceId,
) {
  if (!isValidSyncDeviceId(deviceId)) {
    throw const FormatException('invalid connectivity device id');
  }
  final result = sanitizeResetWatermarks(current);
  for (final name in names) {
    if (name.isEmpty) continue;
    final nextCounter = (result[name]?.counter ?? 0) + 1;
    if (nextCounter > connectivitySyncMaxSafeCount) {
      throw const FormatException('connectivity reset generation overflow');
    }
    result[name] = ResetGeneration(counter: nextCounter, deviceId: deviceId);
  }
  if (result.length > connectivitySyncMaxResetEntries) {
    throw const FormatException('too many connectivity reset watermarks');
  }
  return result;
}

ResetGeneration advanceClearAll(ResetGeneration current, String deviceId) {
  final sanitized = sanitizeClearAll(current);
  if (!isValidSyncDeviceId(deviceId)) {
    throw const FormatException('invalid connectivity device id');
  }
  if (sanitized.counter >= connectivitySyncMaxSafeCount) {
    throw const FormatException('connectivity clear-all generation overflow');
  }
  return ResetGeneration(counter: sanitized.counter + 1, deviceId: deviceId);
}

List<RemoteSnapshotRef> listRemoteSnapshotRefs(Iterable<String> hrefs) {
  final listed = <RemoteSnapshotRef>[];
  final seen = <RemoteSnapshotRef>{};
  for (final href in hrefs) {
    final trimmed = href.replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) continue;
    final lastSlash = trimmed.lastIndexOf('/');
    final segment = lastSlash >= 0 ? trimmed.substring(lastSlash + 1) : trimmed;
    final String fileName;
    try {
      fileName = Uri.decodeComponent(segment);
    } catch (_) {
      continue;
    }
    if (!fileName.endsWith('.json')) continue;
    final stem = fileName.substring(0, fileName.length - 5);
    final dash = stem.lastIndexOf('-');
    if (dash <= 0) continue;
    final deviceId = stem.substring(0, dash);
    final slot = int.tryParse(stem.substring(dash + 1));
    if (slot == null ||
        !isValidSyncDeviceId(deviceId) ||
        slot < 0 ||
        slot >= connectivitySyncSlotCount) {
      continue;
    }
    final ref = RemoteSnapshotRef(deviceId: deviceId, slot: slot);
    if (seen.add(ref)) {
      listed.add(ref);
    }
  }
  return listed;
}

bool isSyncDeviceLimitExceeded(
  List<RemoteSnapshotRef> listed,
  String ownDeviceId,
) {
  if (listed.length > connectivitySyncMaxFiles) return true;
  final devices = {for (final item in listed) item.deviceId};
  if (devices.length > connectivitySyncMaxDevices) return true;
  return !devices.contains(ownDeviceId) &&
      devices.length >= connectivitySyncMaxDevices;
}

bool snapshotMatchesRef(DeviceSnapshot snapshot, RemoteSnapshotRef ref) {
  if (snapshot.v != connectivitySyncProtocolVersion ||
      snapshot.deviceId != ref.deviceId ||
      snapshot.slot != ref.slot ||
      snapshot.slot < 0 ||
      snapshot.slot >= connectivitySyncSlotCount ||
      snapshot.revision <= 0 ||
      snapshot.revision > connectivitySyncMaxSafeCount ||
      snapshot.revision % connectivitySyncSlotCount != snapshot.slot) {
    return false;
  }
  try {
    sanitizeResetWatermarks(snapshot.resets);
    sanitizeResetWatermarks(snapshot.generations);
    sanitizeClearAll(snapshot.clearAll);
  } catch (_) {
    return false;
  }
  for (final entry in snapshot.generations.entries) {
    if (!snapshot.data.containsKey(entry.key) ||
        snapshot.resets[entry.key] != entry.value) {
      return false;
    }
  }
  for (final name in snapshot.data.keys) {
    if (snapshot.generations[name] != snapshot.resets[name]) {
      return false;
    }
  }
  return true;
}

DeviceSnapshot? selectNewestCompleteSnapshot(List<DeviceSnapshot?> candidates) {
  if (candidates.any((item) => item == null)) {
    return null;
  }
  DeviceSnapshot? best;
  for (final candidate in candidates) {
    if (candidate == null) continue;
    if (best == null || candidate.revision > best.revision) {
      best = candidate;
    }
  }
  return best;
}

ResetWatermarks generationsForStats(
  StatsDataMap data,
  ResetWatermarks resets,
) {
  final result = <String, ResetGeneration>{};
  for (final name in data.keys) {
    final gen = resets[name];
    if (gen != null) {
      result[name] = gen;
    }
  }
  return result;
}

void filterSnapshotForActiveResets(
  DeviceSnapshot snapshot,
  ResetWatermarks activeResets,
  ResetGeneration activeClearAll,
) {
  if (snapshot.clearAll.compareTo(activeClearAll) < 0) {
    snapshot.data.clear();
    snapshot.generations.clear();
    return;
  }
  final toRemove = <String>[];
  for (final name in snapshot.data.keys) {
    final required = activeResets[name];
    if (required == null) continue;
    final tag = snapshot.generations[name];
    if (tag == null || tag.compareTo(required) < 0) {
      toRemove.add(name);
    }
  }
  for (final name in toRemove) {
    snapshot.data.remove(name);
    snapshot.generations.remove(name);
  }
}
