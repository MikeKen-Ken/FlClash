import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/common/connectivity_sync_protocol.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:path/path.dart' as p;

class PulledSyncDevice {
  final String device;
  final int updatedAt;
  final int proxyCount;

  const PulledSyncDevice({
    required this.device,
    required this.updatedAt,
    required this.proxyCount,
  });
}

class ConnectivitySyncResult {
  final int deviceCount;
  final int proxyCount;
  final int lastSyncAt;
  final PulledSyncDevice uploaded;
  final List<PulledSyncDevice> pulled;
  final List<String> skipped;

  const ConnectivitySyncResult({
    required this.deviceCount,
    required this.proxyCount,
    required this.lastSyncAt,
    required this.uploaded,
    required this.pulled,
    required this.skipped,
  });
}

String _deviceLabel(String name, String deviceId) {
  final trimmed = name.trim();
  if (trimmed.isNotEmpty) return trimmed;
  final prefix = deviceId.length > 6 ? deviceId.substring(0, 6) : deviceId;
  return 'Device $prefix';
}

String defaultSyncDeviceLabel() {
  var host = Platform.environment['COMPUTERNAME'] ?? '';
  if (host.isEmpty) {
    host = Platform.environment['HOSTNAME'] ?? '';
  }
  final trimmedHost = host.trim();
  final osLabel = switch (Platform.operatingSystem) {
    'windows' => 'Windows',
    'macos' => 'macOS',
    'linux' => 'Linux',
    'android' => 'Android',
    'ios' => 'iOS',
    final other => other,
  };
  return trimmedHost.isEmpty ? osLabel : '$osLabel $trimmedHost';
}

DateTime _dateOnlyLocal(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime? _parseDay(String dayKey) {
  final parts = dayKey.split('-');
  if (parts.length != 3) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;
  return DateTime(year, month, day);
}

StatsDataMap pruneStatsData(StatsDataMap data, {DateTime? now}) {
  final today = _dateOnlyLocal(now ?? DateTime.now());
  final cutoff = today.subtract(
    const Duration(days: connectivityRetentionDays - 1),
  );
  final pruned = <String, ProxyConnectivityEntry>{};
  for (final entry in data.entries) {
    final days = <String, DayConnectivityCounts>{};
    for (final dayEntry in entry.value.days.entries) {
      final parsed = _parseDay(dayEntry.key);
      if (parsed == null) continue;
      if (parsed.isBefore(cutoff) || parsed.isAfter(today)) continue;
      final c = dayEntry.value;
      if (c.success > 0 || c.failure > 0 || c.delaySum > 0) {
        days[dayEntry.key] = c;
      }
    }
    if (days.isNotEmpty) {
      pruned[entry.key] = ProxyConnectivityEntry(
        days: days,
        lastSuccessAt: math.max(0, entry.value.lastSuccessAt),
      );
    }
  }
  return pruned;
}

StatsDataMap subtractStatsData(StatsDataMap current, StatsDataMap imported) {
  final result = <String, ProxyConnectivityEntry>{};
  for (final entry in current.entries) {
    final priorDays = imported[entry.key]?.days ?? const {};
    final days = <String, DayConnectivityCounts>{};
    for (final dayEntry in entry.value.days.entries) {
      final prev = priorDays[dayEntry.key] ?? const DayConnectivityCounts();
      final own = DayConnectivityCounts(
        success: math.max(0, dayEntry.value.success - prev.success),
        failure: math.max(0, dayEntry.value.failure - prev.failure),
        delaySum: math.max(0, dayEntry.value.delaySum - prev.delaySum),
      );
      if (own.success > 0 || own.failure > 0 || own.delaySum > 0) {
        days[dayEntry.key] = own;
      }
    }
    if (days.isNotEmpty) {
      result[entry.key] = ProxyConnectivityEntry(
        days: days,
        lastSuccessAt: math.max(0, entry.value.lastSuccessAt),
      );
    }
  }
  return result;
}

int _cappedAdd(int a, int b) {
  final safeA = a > 0 ? a : 0;
  final safeB = b > 0 ? b : 0;
  final sum = safeA + safeB;
  if (sum > connectivitySyncMaxSafeCount) {
    return connectivitySyncMaxSafeCount;
  }
  return sum;
}

StatsDataMap addStatsData(StatsDataMap target, StatsDataMap source) {
  final combined = <String, ProxyConnectivityEntry>{};
  for (final entry in target.entries) {
    combined[entry.key] = ProxyConnectivityEntry(
      days: Map<String, DayConnectivityCounts>.from(entry.value.days),
      lastSuccessAt: math.max(0, entry.value.lastSuccessAt),
    );
  }
  for (final entry in source.entries) {
    final existing = combined[entry.key];
    final days = existing != null
        ? Map<String, DayConnectivityCounts>.from(existing.days)
        : <String, DayConnectivityCounts>{};
    for (final dayEntry in entry.value.days.entries) {
      final prev = days[dayEntry.key] ?? const DayConnectivityCounts();
      final src = dayEntry.value;
      days[dayEntry.key] = DayConnectivityCounts(
        success: _cappedAdd(prev.success, src.success),
        failure: _cappedAdd(prev.failure, src.failure),
        delaySum: _cappedAdd(prev.delaySum, src.delaySum),
      );
    }
    combined[entry.key] = ProxyConnectivityEntry(
      days: days,
      lastSuccessAt: math.max(
        existing?.lastSuccessAt ?? 0,
        math.max(0, entry.value.lastSuccessAt),
      ),
    );
  }
  return combined;
}

Future<void> _atomicWriteJson(
  String filePath,
  Map<String, dynamic> payload,
) async {
  final file = File(filePath);
  await file.parent.create(recursive: true);
  final ts = DateTime.now().microsecondsSinceEpoch;
  final tmpFile = File('$filePath.tmp.$ts');
  await tmpFile.writeAsString(json.encode(payload), flush: true);
  await tmpFile.rename(filePath);
}

Future<ConnectivitySyncState> loadConnectivitySyncState(
  String homeDir, {
  DateTime? now,
}) async {
  final path = p.join(homeDir, connectivitySyncStateFileName);
  final file = File(path);
  ConnectivitySyncState? parsed;
  try {
    if (await file.exists()) {
      final decoded = json.decode(await file.readAsString());
      if (decoded is Map) {
        final candidate = ConnectivitySyncState.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        final validVersion =
            candidate.v == 1 ||
            candidate.v == connectivitySyncProtocolVersion;
        if (validVersion && isValidSyncDeviceId(candidate.deviceId)) {
          parsed = candidate;
        }
      }
    }
  } catch (_) {
    parsed = null;
  }
  final state =
      parsed ?? ConnectivitySyncState(deviceId: generateSyncDeviceId());
  return ConnectivitySyncState(
    v: connectivitySyncProtocolVersion,
    deviceId: state.deviceId,
    revision: state.revision,
    lastOthers: pruneStatsData(state.lastOthers, now: now),
    resets: sanitizeResetWatermarks(state.resets),
    clearAll: sanitizeClearAll(state.clearAll),
    lastSyncAt: state.lastSyncAt,
  );
}

Future<void> _saveSyncState(String homeDir, ConnectivitySyncState state) {
  final statePath = p.join(homeDir, connectivitySyncStateFileName);
  return _atomicWriteJson(statePath, state.toJson());
}

Future<ConnectivitySyncResult> syncConnectivityStats({
  required WebDavTransferClient client,
  required String homeDir,
  String? deviceName,
  DateTime? now,
}) async {
  await client.mkcol(connectivitySyncRemoteRoot);
  await client.mkcol(connectivitySyncRemoteVersionDir);
  await client.mkcol(connectivitySyncRemoteDevicesDir);

  var state = await loadConnectivitySyncState(homeDir, now: now);
  final xml = await client.propfind(connectivitySyncRemoteDevicesDir, depth: 1);
  final hrefs = parseWebDavPropfindHrefs(xml);
  final listed = listRemoteSnapshotRefs(hrefs);
  if (isSyncDeviceLimitExceeded(listed, state.deviceId)) {
    throw const FormatException('Too many connectivity sync devices');
  }

  final byDevice = <String, List<RemoteSnapshotRef>>{};
  for (final ref in listed) {
    byDevice.putIfAbsent(ref.deviceId, () => []).add(ref);
  }

  final newestByDevice = <String, DeviceSnapshot>{};
  final skipped = <String>[];
  for (final entry in byDevice.entries) {
    final candidates = <DeviceSnapshot?>[];
    String? skipReason;
    for (final ref in entry.value) {
      final fileName = snapshotFileName(ref.deviceId, ref.slot);
      final path = '$connectivitySyncRemoteDevicesDir/$fileName';
      try {
        final bytes = await client.getWithMaxBytes(
          path,
          maxBytes: connectivitySyncMaxSnapshotBytes,
        );
        final decoded = json.decode(utf8.decode(bytes));
        if (decoded is! Map) {
          skipReason = 'invalid snapshot payload';
          candidates.add(null);
          break;
        }
        final snapshot = DeviceSnapshot.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        if (!snapshotMatchesRef(snapshot, ref)) {
          skipReason = 'snapshot identity mismatch';
          candidates.add(null);
          break;
        }
        final prunedSnapshot = DeviceSnapshot(
          v: snapshot.v,
          deviceId: snapshot.deviceId,
          revision: snapshot.revision,
          slot: snapshot.slot,
          updatedAt: snapshot.updatedAt,
          resets: snapshot.resets,
          generations: snapshot.generations,
          data: pruneStatsData(snapshot.data, now: now),
          clearAll: snapshot.clearAll,
          deviceName: snapshot.deviceName,
        );
        candidates.add(prunedSnapshot);
      } catch (error) {
        skipReason = 'unreadable snapshot: $error';
        candidates.add(null);
        break;
      }
    }
    final newest = selectNewestCompleteSnapshot(candidates);
    if (newest != null) {
      newestByDevice[entry.key] = newest;
    } else {
      var label = _deviceLabel('', entry.key);
      if (entry.key == state.deviceId) {
        label = 'This device';
      }
      skipped.add('$label: ${skipReason ?? 'incomplete snapshot'}');
    }
  }

  final localStats = await loadConnectivityStats(homeDir);
  final embedded = LocalSyncMetadata.fromRaw(localStats.rawSync);
  final activeResets = mergeResetWatermarks([
    state.resets,
    embedded.resetWatermarks,
    for (final item in newestByDevice.values) item.resets,
  ]);
  final activeClearAll = mergeClearAll([
    state.clearAll,
    embedded.clearAll,
    for (final item in newestByDevice.values) item.clearAll,
  ]);

  var remoteOthers = <String, ProxyConnectivityEntry>{};
  final pulled = <PulledSyncDevice>[];
  for (final entry in newestByDevice.entries) {
    final snapshot = entry.value;
    filterSnapshotForActiveResets(snapshot, activeResets, activeClearAll);
    if (entry.key != state.deviceId) {
      remoteOthers = addStatsData(remoteOthers, snapshot.data);
      pulled.add(
        PulledSyncDevice(
          device: _deviceLabel(snapshot.deviceName, entry.key),
          updatedAt: snapshot.updatedAt,
          proxyCount: snapshot.data.length,
        ),
      );
    }
  }
  pulled.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  remoteOthers = pruneStatsData(remoteOthers, now: now);

  var localData = pruneStatsData(localStats.data, now: now);
  var baseline = state.lastOthers;
  if (localStats.rawSync != null) {
    baseline = pruneStatsData(embedded.lastOthers, now: now);
  }
  if (activeClearAll.compareTo(embedded.clearAll) > 0) {
    localData = <String, ProxyConnectivityEntry>{};
    baseline = <String, ProxyConnectivityEntry>{};
  }
  for (final entry in activeResets.entries) {
    final prev = embedded.resetWatermarks[entry.key];
    if (prev == null || entry.value.compareTo(prev) > 0) {
      localData.remove(entry.key);
      baseline.remove(entry.key);
    }
  }

  final own = pruneStatsData(subtractStatsData(localData, baseline), now: now);
  final merged = pruneStatsData(addStatsData(own, remoteOthers), now: now);
  final nextLocalFile = ConnectivityStatsFile(
    version: connectivityStatsStoreVersion,
    data: merged,
    rawSync: LocalSyncMetadata(
      lastOthers: remoteOthers,
      resetWatermarks: activeResets,
      clearAll: activeClearAll,
    ).toJson(),
  );
  final statsPath = p.join(homeDir, connectivityStatsFileName);
  await _atomicWriteJson(statsPath, nextLocalFile.toJson());

  // Persist adopted reset watermarks before uploading so upload failure never
  // discards reset-wins state.
  state = state.copyWith(resets: activeResets, clearAll: activeClearAll);
  await _saveSyncState(homeDir, state);

  final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final ownRemoteRev = newestByDevice[state.deviceId]?.revision ?? 0;
  final revision = math.max(state.revision, ownRemoteRev) + 1;
  if (revision > connectivitySyncMaxSafeCount) {
    throw const FormatException('connectivity snapshot revision overflow');
  }
  final slot = revision % connectivitySyncSlotCount;
  final label = (deviceName ?? defaultSyncDeviceLabel()).trim();
  final ownSnapshot = DeviceSnapshot(
    v: connectivitySyncProtocolVersion,
    deviceId: state.deviceId,
    revision: revision,
    slot: slot,
    updatedAt: nowMs,
    resets: activeResets,
    generations: generationsForStats(own, activeResets),
    data: own,
    clearAll: activeClearAll,
    deviceName: label,
  );
  final encodedOwn = utf8.encode(json.encode(ownSnapshot.toJson()));
  if (encodedOwn.length > connectivitySyncMaxSnapshotBytes) {
    throw const FormatException('connectivity snapshot exceeds 2 MiB limit');
  }
  final fileName = snapshotFileName(state.deviceId, slot);
  final ownPath = '$connectivitySyncRemoteDevicesDir/$fileName';
  await client.putBytes(ownPath, encodedOwn, contentType: 'application/json');

  state = state.copyWith(
    revision: revision,
    lastOthers: remoteOthers,
    resets: activeResets,
    clearAll: activeClearAll,
    lastSyncAt: nowMs,
  );
  await _saveSyncState(homeDir, state);

  return ConnectivitySyncResult(
    deviceCount: math.max(newestByDevice.length, 1),
    proxyCount: merged.length,
    lastSyncAt: nowMs,
    uploaded: PulledSyncDevice(
      device: label,
      updatedAt: nowMs,
      proxyCount: own.length,
    ),
    pulled: pulled,
    skipped: skipped,
  );
}

Future<void> resetConnectivityStats(
  String homeDir, {
  String? proxyName,
  DateTime? now,
}) async {
  if (homeDir.isEmpty) return;
  var state = await loadConnectivitySyncState(homeDir, now: now);
  final localStats = await loadConnectivityStats(homeDir);
  final embedded = LocalSyncMetadata.fromRaw(localStats.rawSync);
  final activeResets = mergeResetWatermarks([
    state.resets,
    embedded.resetWatermarks,
  ]);
  final baseClearAll = mergeClearAll([state.clearAll, embedded.clearAll]);
  final targetName = proxyName?.trim();
  final nextData = Map<String, ProxyConnectivityEntry>.from(localStats.data);
  final baseOthers = localStats.rawSync != null
      ? embedded.lastOthers
      : state.lastOthers;
  var nextOthers = Map<String, ProxyConnectivityEntry>.from(baseOthers);
  var nextResets = activeResets;
  var nextClearAll = baseClearAll;
  if (targetName != null && targetName.isNotEmpty) {
    final targets = [targetName];
    nextResets = advanceResetWatermarks(activeResets, targets, state.deviceId);
    nextData.remove(targetName);
    nextOthers.remove(targetName);
  } else {
    nextClearAll = advanceClearAll(baseClearAll, state.deviceId);
    nextData.clear();
    nextOthers = <String, ProxyConnectivityEntry>{};
  }
  final replacement = ConnectivityStatsFile(
    version: connectivityStatsStoreVersion,
    data: nextData,
    rawSync: LocalSyncMetadata(
      lastOthers: nextOthers,
      resetWatermarks: nextResets,
      clearAll: nextClearAll,
    ).toJson(),
  );
  final statsPath = p.join(homeDir, connectivityStatsFileName);
  await _atomicWriteJson(statsPath, replacement.toJson());
  state = state.copyWith(
    lastOthers: nextOthers,
    resets: nextResets,
    clearAll: nextClearAll,
  );
  await _saveSyncState(homeDir, state);
}
