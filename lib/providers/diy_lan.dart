import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LanDevicePolicyNotifier extends Notifier<LanDevicePolicy> {
  var _mutated = false;

  @override
  LanDevicePolicy build() {
    _mutated = false;
    unawaited(_restore());
    return const LanDevicePolicy();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(lanDevicePolicyPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is Map) {
        state = LanDevicePolicy.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(LanDevicePolicy next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(lanDevicePolicyPrefKey, json.encode(next.toJson()));
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setMaxDevices(int maxDevices) async {
    _mutated = true;
    final clamped = maxDevices < 0 ? 0 : maxDevices;
    final next = state.copyWith(maxDevices: clamped);
    state = next;
    await _persist(next);
  }

  Future<void> setOverLimitAction(String action) async {
    if (!lanOverLimitActions.contains(action)) return;
    _mutated = true;
    final next = state.copyWith(overLimitAction: action);
    state = next;
    await _persist(next);
  }

  Future<void> blockDevice(String ip) async {
    final trimmed = ip.trim();
    if (trimmed.isEmpty || state.blockedDevices.contains(trimmed)) return;
    _mutated = true;
    final next = state.copyWith(
      blockedDevices: [...state.blockedDevices, trimmed],
    );
    state = next;
    await _persist(next);
    await disconnectIp(trimmed);
  }

  Future<void> disconnectIp(String ip) async {
    final trimmed = ip.trim();
    if (trimmed.isEmpty) return;
    if (ref.read(coreStatusProvider) != CoreStatus.connected) return;
    try {
      final core = ref.read(coreHandlerProvider);
      final ids = await core.getConnectionsWith(
        (rows) => [
          for (final conn in rows)
            if (conn.metadata.sourceIP.trim() == trimmed) conn.id,
        ],
      );
      for (final id in ids) {
        await core.closeConnection(id);
      }
    } catch (_) {
      // Ignore connection cleanup errors when core is disconnected.
    }
  }

  Future<void> unblockDevice(String ip) async {
    final trimmed = ip.trim();
    if (!state.blockedDevices.contains(trimmed)) return;
    _mutated = true;
    final next = state.copyWith(
      blockedDevices: [
        for (final item in state.blockedDevices)
          if (item != trimmed) item,
      ],
    );
    state = next;
    await _persist(next);
  }

  Future<void> applyToCore() async {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) {
      throw const MessageException('No active profile selected');
    }
    final setupAction = ref.read(setupActionProvider.notifier);
    final baseYaml = await setupAction.getProfileWithId(profileId);
    final session = ref.read(diySessionProvider);
    final payload = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: baseYaml,
      rules: session.rules,
      offlineMode: session.offlineMode,
      adsBlockEnabled: session.adsBlockEnabled,
      lanPolicy: state,
    );
    await ref.read(coreHandlerProvider).applyRulesOnly(payload: payload);
  }

  Future<List<String>> fetchActiveRemoteDevices() async {
    final localIps = <String>{};
    try {
      final interfaces = await NetworkInterface.list(includeLinkLocal: false);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          localIps.add(addr.address);
        }
      }
    } catch (_) {
      // Keep querying core even when local interface listing fails.
    }
    final core = ref.read(coreHandlerProvider);
    return core.getConnectionsWith(
      (rows) => extractRemoteLanDeviceIps(rows, localIps),
    );
  }
}

final lanDevicePolicyProvider =
    NotifierProvider<LanDevicePolicyNotifier, LanDevicePolicy>(
      LanDevicePolicyNotifier.new,
    );

const lanRuntimeOverridesPrefKey = 'diy.lan.runtimeOverrides';

/// Explicit runtime overrides for LAN security features (`Randomize safe port`
/// / `Allow LAN`). When fields are null, the active script/YAML owns them.
class LanRuntimeOverrides {
  final int? mixedPortOverride;
  final bool? allowLanOverride;
  final bool disableStrictRouteForLan;

  const LanRuntimeOverrides({
    this.mixedPortOverride,
    this.allowLanOverride,
    this.disableStrictRouteForLan = false,
  });

  bool get hasAnyOverride =>
      mixedPortOverride != null ||
      allowLanOverride != null ||
      disableStrictRouteForLan;

  LanRuntimeOverrides copyWith({
    int? Function()? mixedPortOverride,
    bool? Function()? allowLanOverride,
    bool? disableStrictRouteForLan,
  }) {
    return LanRuntimeOverrides(
      mixedPortOverride: mixedPortOverride != null
          ? mixedPortOverride()
          : this.mixedPortOverride,
      allowLanOverride: allowLanOverride != null
          ? allowLanOverride()
          : this.allowLanOverride,
      disableStrictRouteForLan:
          disableStrictRouteForLan ?? this.disableStrictRouteForLan,
    );
  }

  Map<String, Object?> toJson() => {
    if (mixedPortOverride != null) 'mixedPortOverride': mixedPortOverride,
    if (allowLanOverride != null) 'allowLanOverride': allowLanOverride,
    if (disableStrictRouteForLan) 'disableStrictRouteForLan': true,
  };

  factory LanRuntimeOverrides.fromJson(Map<String, Object?> json) {
    final rawPort = json['mixedPortOverride'];
    final parsedPort = rawPort is num ? rawPort.toInt() : null;
    final port = parsedPort != null && parsedPort > 0 && parsedPort <= 65535
        ? parsedPort
        : null;
    final rawAllowLan = json['allowLanOverride'];
    return LanRuntimeOverrides(
      mixedPortOverride: port,
      allowLanOverride: rawAllowLan is bool ? rawAllowLan : null,
      disableStrictRouteForLan: json['disableStrictRouteForLan'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LanRuntimeOverrides &&
            other.mixedPortOverride == mixedPortOverride &&
            other.allowLanOverride == allowLanOverride &&
            other.disableStrictRouteForLan == disableStrictRouteForLan;
  }

  @override
  int get hashCode => Object.hash(
    mixedPortOverride,
    allowLanOverride,
    disableStrictRouteForLan,
  );
}

class LanRuntimeOverridesNotifier extends Notifier<LanRuntimeOverrides> {
  var _mutated = false;

  @override
  LanRuntimeOverrides build() {
    _mutated = false;
    unawaited(_restore());
    return const LanRuntimeOverrides();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(lanRuntimeOverridesPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is Map) {
        state = LanRuntimeOverrides.fromJson(
          Map<String, Object?>.from(decoded),
        );
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(LanRuntimeOverrides next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = next.toJson();
      if (payload.isEmpty) {
        await prefs.remove(lanRuntimeOverridesPrefKey);
      } else {
        await prefs.setString(lanRuntimeOverridesPrefKey, json.encode(payload));
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setMixedPortOverride(int? port) async {
    _mutated = true;
    final valid = port != null && port > 0 && port <= 65535 ? port : null;
    final next = state.copyWith(mixedPortOverride: () => valid);
    state = next;
    await _persist(next);
  }

  Future<void> setAllowLanOverride(
    bool? allowLan, {
    bool? disableStrictRouteForLan,
  }) async {
    _mutated = true;
    final nextDisableStrict =
        disableStrictRouteForLan ??
        (allowLan == true ? state.disableStrictRouteForLan : false);
    final next = state.copyWith(
      allowLanOverride: () => allowLan,
      disableStrictRouteForLan: nextDisableStrict,
    );
    state = next;
    await _persist(next);
  }

  Future<void> resetAll() async {
    _mutated = true;
    state = const LanRuntimeOverrides();
    await _persist(state);
  }
}

final lanRuntimeOverridesProvider =
    NotifierProvider<LanRuntimeOverridesNotifier, LanRuntimeOverrides>(
      LanRuntimeOverridesNotifier.new,
    );

class AppliedProfileNetworkNotifier
    extends Notifier<ExtractedProfileNetworkConfig> {
  @override
  ExtractedProfileNetworkConfig build() =>
      const ExtractedProfileNetworkConfig();

  void setExtracted(ExtractedProfileNetworkConfig next) {
    if (state != next) {
      state = next;
    }
  }
}

final appliedProfileNetworkProvider =
    NotifierProvider<
      AppliedProfileNetworkNotifier,
      ExtractedProfileNetworkConfig
    >(AppliedProfileNetworkNotifier.new);

final effectiveMixedPortProvider = Provider<int>((ref) {
  final fallbackPort = ref.watch(
    patchClashConfigProvider.select((state) => state.mixedPort),
  );
  final overridePort = ref.watch(
    lanRuntimeOverridesProvider.select((state) => state.mixedPortOverride),
  );
  if (overridePort != null) {
    return overridePort;
  }
  final appliedPort = ref.watch(
    appliedProfileNetworkProvider.select((state) => state.mixedPort),
  );
  return appliedPort ?? fallbackPort;
});

final effectiveAllowLanProvider = Provider<bool>((ref) {
  final overrideAllowLan = ref.watch(
    lanRuntimeOverridesProvider.select((state) => state.allowLanOverride),
  );
  if (overrideAllowLan != null) {
    return overrideAllowLan;
  }
  return ref.watch(
    appliedProfileNetworkProvider.select((state) => state.allowLan),
  );
});
