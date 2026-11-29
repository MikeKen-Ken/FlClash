import 'dart:io';
import 'dart:math' as math;

import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/models.dart';

const lanSafePortMin = 10000;
const lanSafePortMax = 49151;
const lanDisallowedPorts = {7890, 7897, 7898, 7899};
const lanOverLimitActions = ['reject', 'allow'];
const lanMaxDevicesPresets = [0, 1, 3, 5, 10];
const lanDevicePolicyPrefKey = 'diy.lanDevicePolicy';

int pickRandomSafeMixedPort({int? currentPort, math.Random? random}) {
  final rng = random ?? math.Random.secure();
  final span = lanSafePortMax - lanSafePortMin + 1;
  for (var attempt = 0; attempt < 64; attempt++) {
    final candidate = lanSafePortMin + rng.nextInt(span);
    if (lanDisallowedPorts.contains(candidate)) {
      continue;
    }
    if (currentPort != null && candidate == currentPort) {
      continue;
    }
    return candidate;
  }
  return 17901;
}

Future<bool> _isLoopbackPortFree(int port) async {
  try {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    await socket.close();
    return true;
  } catch (_) {
    return false;
  }
}

Future<int> findAvailableSafeMixedPort({
  int? currentPort,
  math.Random? random,
}) async {
  for (var attempt = 0; attempt < 24; attempt++) {
    final candidate = pickRandomSafeMixedPort(
      currentPort: currentPort,
      random: random,
    );
    if (await _isLoopbackPortFree(candidate)) {
      return candidate;
    }
  }
  return pickRandomSafeMixedPort(currentPort: currentPort, random: random);
}

PatchClashConfig applyAllowLanWithStrictRouteMutex(
  PatchClashConfig config,
  bool allowLan,
) {
  if (allowLan && config.tunOverride.strictRoute) {
    return config.copyWith(
      allowLan: true,
      tunOverride: config.tunOverride.copyWith(strictRoute: false),
    );
  }
  return config.copyWith(allowLan: allowLan);
}

class LanDevicePolicy {
  final int maxDevices;
  final String overLimitAction;
  final List<String> blockedDevices;

  const LanDevicePolicy({
    this.maxDevices = 0,
    this.overLimitAction = 'reject',
    this.blockedDevices = const [],
  });

  factory LanDevicePolicy.fromJson(Map<String, dynamic> json) {
    final rawAction = json['overLimitAction'] as String? ?? 'reject';
    var action = 'reject';
    if (lanOverLimitActions.contains(rawAction)) {
      action = rawAction;
    }
    final rawBlocked = json['blockedDevices'] as List? ?? const [];
    final blocked = <String>[];
    for (final item in rawBlocked) {
      final ip = item.toString().trim();
      if (ip.isNotEmpty && !blocked.contains(ip)) {
        blocked.add(ip);
      }
    }
    final rawMax = (json['maxDevices'] as num?)?.toInt() ?? 0;
    return LanDevicePolicy(
      maxDevices: rawMax < 0 ? 0 : rawMax,
      overLimitAction: action,
      blockedDevices: blocked,
    );
  }

  LanDevicePolicy copyWith({
    int? maxDevices,
    String? overLimitAction,
    List<String>? blockedDevices,
  }) {
    return LanDevicePolicy(
      maxDevices: maxDevices ?? this.maxDevices,
      overLimitAction: overLimitAction ?? this.overLimitAction,
      blockedDevices: blockedDevices ?? this.blockedDevices,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'maxDevices': maxDevices,
      'overLimitAction': overLimitAction,
      'blockedDevices': blockedDevices,
    };
  }

  @override
  bool operator ==(Object other) {
    if (other is! LanDevicePolicy) return false;
    if (other.maxDevices != maxDevices ||
        other.overLimitAction != overLimitAction ||
        other.blockedDevices.length != blockedDevices.length) {
      return false;
    }
    for (var i = 0; i < blockedDevices.length; i++) {
      if (other.blockedDevices[i] != blockedDevices[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode {
    return Object.hash(
      maxDevices,
      overLimitAction,
      Object.hashAll(blockedDevices),
    );
  }
}

List<String> extractRemoteLanDeviceIps(
  Iterable<TrackerInfo> connections,
  Set<String> localIps,
) {
  final result = <String>{};
  for (final conn in connections) {
    final sourceIp = conn.metadata.sourceIP.trim();
    if (sourceIp.isEmpty ||
        sourceIp == '::1' ||
        sourceIp.startsWith('127.') ||
        localIps.contains(sourceIp)) {
      continue;
    }
    if (conn.metadata.process.trim().isNotEmpty) {
      continue;
    }
    result.add(sourceIp);
  }
  final sorted = result.toList();
  sorted.sort();
  return sorted;
}

String injectLanPolicyIntoYaml(String baseRuntimeYaml, LanDevicePolicy policy) {
  final parsed = loadPlainYaml(baseRuntimeYaml);
  final root = <String, Object?>{};
  if (parsed is Map) {
    for (final entry in parsed.entries) {
      root[entry.key.toString()] = entry.value;
    }
  }
  final rawCfa = root['clash-for-android'];
  final cfa = <String, Object?>{};
  if (rawCfa is Map) {
    for (final entry in rawCfa.entries) {
      cfa[entry.key.toString()] = entry.value;
    }
  }
  cfa['lan-blocked-devices'] = List<String>.from(policy.blockedDevices);
  cfa['lan-max-devices'] = policy.maxDevices;
  cfa['lan-over-limit-action'] = policy.overLimitAction;
  root['clash-for-android'] = cfa;
  return yaml.encode(root);
}
