import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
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
