import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const adsBlockEnabledPrefKey = 'diy.session.adsBlockEnabled';

class DiySessionState {
  final List<SessionRule> rules;
  final bool offlineMode;
  final bool adsBlockEnabled;

  const DiySessionState({
    this.rules = const [],
    this.offlineMode = false,
    this.adsBlockEnabled = true,
  });

  DiySessionState copyWith({
    List<SessionRule>? rules,
    bool? offlineMode,
    bool? adsBlockEnabled,
  }) {
    return DiySessionState(
      rules: rules ?? this.rules,
      offlineMode: offlineMode ?? this.offlineMode,
      adsBlockEnabled: adsBlockEnabled ?? this.adsBlockEnabled,
    );
  }
}

class DiySessionNotifier extends Notifier<DiySessionState> {
  var _adsMutated = false;

  @override
  DiySessionState build() {
    _adsMutated = false;
    unawaited(_restoreAdsBlock());
    return const DiySessionState();
  }

  Future<void> _restoreAdsBlock() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _adsMutated) return;
      final saved = prefs.getBool(adsBlockEnabledPrefKey);
      if (saved != null && state.adsBlockEnabled != saved) {
        state = state.copyWith(adsBlockEnabled: saved);
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> addRule({
    required String ruleType,
    required String payload,
    required String target,
  }) async {
    final trimmed = payload.trim();
    if (trimmed.isEmpty) return;
    final id = 'sr-${DateTime.now().microsecondsSinceEpoch}';
    final rule = SessionRule(
      id: id,
      ruleType: ruleType,
      payload: trimmed,
      target: target,
    );
    state = state.copyWith(rules: [rule, ...state.rules]);
    await _tryApplyHotRules();
  }

  Future<void> removeRule(String id) async {
    state = state.copyWith(
      rules: [
        for (final item in state.rules)
          if (item.id != id) item,
      ],
    );
    await _tryApplyHotRules();
  }

  Future<void> clearRules() async {
    if (state.rules.isEmpty) return;
    state = state.copyWith(rules: const []);
    await _tryApplyHotRules();
  }

  Future<void> setOfflineMode(bool enabled) async {
    if (state.offlineMode == enabled) return;
    state = state.copyWith(offlineMode: enabled);
    await _tryApplyHotRules();
  }

  Future<void> setAdsBlockEnabled(bool enabled) async {
    if (state.adsBlockEnabled == enabled) return;
    _adsMutated = true;
    state = state.copyWith(adsBlockEnabled: enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(adsBlockEnabledPrefKey, enabled);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
    await _tryApplyHotRules();
  }

  Future<void> onOutboundModeChanged(Mode mode) => _tryApplyHotRules();

  Future<void> _tryApplyHotRules() async {
    if (ref.read(currentProfileIdProvider) == null ||
        ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    try {
      await applyHotRules();
    } catch (e) {
      commonPrint.log('applyHotRules failed: $e', logLevel: LogLevel.warning);
    }
  }

  Future<void> applyHotRules() async {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) {
      throw const MessageException('No active profile selected');
    }
    final setupAction = ref.read(setupActionProvider.notifier);
    final baseYaml = await setupAction.getProfileWithId(profileId);
    final outboundMode = ref.read(patchClashConfigProvider).mode;
    final payload = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: baseYaml,
      rules: state.rules,
      offlineMode: state.offlineMode,
      outboundMode: outboundMode,
      adsBlockEnabled: state.adsBlockEnabled,
      lanPolicy: ref.read(lanDevicePolicyProvider),
    );
    await ref.read(coreHandlerProvider).applyRulesOnly(payload: payload);
  }
}

final diySessionProvider =
    NotifierProvider<DiySessionNotifier, DiySessionState>(
      DiySessionNotifier.new,
    );
