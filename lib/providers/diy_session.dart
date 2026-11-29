import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DiySessionState {
  final List<SessionRule> rules;
  final bool offlineMode;

  const DiySessionState({this.rules = const [], this.offlineMode = false});

  DiySessionState copyWith({List<SessionRule>? rules, bool? offlineMode}) {
    return DiySessionState(
      rules: rules ?? this.rules,
      offlineMode: offlineMode ?? this.offlineMode,
    );
  }
}

class DiySessionNotifier extends Notifier<DiySessionState> {
  @override
  DiySessionState build() => const DiySessionState();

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

  Future<void> _tryApplyHotRules() async {
    if (ref.read(currentProfileIdProvider) == null) {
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
    final payload = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: baseYaml,
      rules: state.rules,
      offlineMode: state.offlineMode,
      lanPolicy: ref.read(lanDevicePolicyProvider),
    );
    await ref.read(coreHandlerProvider).applyRulesOnly(payload: payload);
  }
}

final diySessionProvider =
    NotifierProvider<DiySessionNotifier, DiySessionState>(
      DiySessionNotifier.new,
    );
