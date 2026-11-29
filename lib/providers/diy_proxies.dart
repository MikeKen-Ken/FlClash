import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _connectivitySortPrefKey = 'diy.connectivitySortEnabled';

enum PinnedTapOutcome { pin, testDelay, unpin }

/// Distinguishes a single tap on an already-pinned proxy (tests delay while
/// keeping the pin) from a quick double tap (clears the pin).
class PinnedTapTracker {
  PinnedTapTracker({this.doubleTapWindow = const Duration(milliseconds: 350)});

  final Duration doubleTapWindow;
  String? _lastGroupName;
  String? _lastProxyName;
  DateTime? _lastTapAt;

  PinnedTapOutcome handleTap({
    required String groupName,
    required String proxyName,
    required bool isPinned,
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();
    if (!isPinned) {
      clear();
      return PinnedTapOutcome.pin;
    }

    final sameTarget =
        _lastGroupName == groupName && _lastProxyName == proxyName;
    final previous = _lastTapAt;
    if (sameTarget &&
        previous != null &&
        timestamp.difference(previous) <= doubleTapWindow) {
      clear();
      return PinnedTapOutcome.unpin;
    }

    _lastGroupName = groupName;
    _lastProxyName = proxyName;
    _lastTapAt = timestamp;
    return PinnedTapOutcome.testDelay;
  }

  void clear() {
    _lastGroupName = null;
    _lastProxyName = null;
    _lastTapAt = null;
  }
}

final defaultPinnedTapTracker = PinnedTapTracker();

class ConnectivitySortEnabledNotifier extends Notifier<bool> {
  var _mutated = false;

  @override
  bool build() {
    _mutated = false;
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final saved = prefs.getBool(_connectivitySortPrefKey);
      if (saved != null && state != saved) {
        state = saved;
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setEnabled(bool value) async {
    _mutated = true;
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_connectivitySortPrefKey, value);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> toggle() => setEnabled(!state);
}

final connectivitySortEnabledProvider =
    NotifierProvider<ConnectivitySortEnabledNotifier, bool>(
      ConnectivitySortEnabledNotifier.new,
    );

class SelectedRegionByGroupNotifier extends Notifier<Map<String, String?>> {
  @override
  Map<String, String?> build() => const {};

  void select(String groupName, String? flag) {
    final normalized = flag != null && flag.isNotEmpty ? flag : null;
    if (state[groupName] == normalized) {
      return;
    }
    state = {...state, groupName: normalized};
  }

  void toggle(String groupName, String flag) {
    final current = state[groupName];
    select(groupName, current == flag ? null : flag);
  }
}

final selectedRegionByGroupProvider =
    NotifierProvider<SelectedRegionByGroupNotifier, Map<String, String?>>(
      SelectedRegionByGroupNotifier.new,
    );

class CustomRegionOrderNotifier extends Notifier<List<String>> {
  var _mutated = false;

  @override
  List<String> build() {
    _mutated = false;
    unawaited(_restore());
    return List<String>.from(defaultCustomProxyOrder);
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(customProxyOrderPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! List) return;
      final normalized = normalizeCustomRegionOrder(
        decoded.map((item) => item.toString()),
      );
      state = normalized;
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(List<String> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(customProxyOrderPrefKey, json.encode(next));
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setOrder(List<String> nextOrder) async {
    _mutated = true;
    final normalized = normalizeCustomRegionOrder(nextOrder);
    state = normalized;
    await _persist(normalized);
  }

  Future<void> moveUp(int index) async {
    if (index <= 0 || index >= state.length) return;
    final next = List<String>.from(state);
    final item = next.removeAt(index);
    next.insert(index - 1, item);
    await setOrder(next);
  }

  Future<void> moveDown(int index) async {
    if (index < 0 || index >= state.length - 1) return;
    final next = List<String>.from(state);
    final item = next.removeAt(index);
    next.insert(index + 1, item);
    await setOrder(next);
  }

  Future<void> addFlag(String flag) async {
    final trimmed = flag.trim();
    if (trimmed.isEmpty || state.contains(trimmed)) return;
    await setOrder([...state, trimmed]);
  }

  Future<void> removeFlag(String flag) async {
    if (state.length <= 1) return;
    await setOrder([
      for (final item in state)
        if (item != flag) item,
    ]);
  }

  Future<void> reset() => setOrder(List<String>.from(defaultCustomProxyOrder));
}

final customRegionOrderProvider =
    NotifierProvider<CustomRegionOrderNotifier, List<String>>(
      CustomRegionOrderNotifier.new,
    );

final connectivityStatsProvider = FutureProvider<ConnectivityStatsFile>((
  ref,
) async {
  ref.watch(sortNumProvider);
  try {
    final homeDir = await appPath.homeDirPath;
    return await loadConnectivityStats(homeDir);
  } catch (_) {
    return ConnectivityStatsFile.empty;
  }
});

final effectiveDelayByProxyProvider = Provider<Map<String, int>>((ref) {
  final stats =
      ref.watch(connectivityStatsProvider).asData?.value ??
      ConnectivityStatsFile.empty;
  if (stats.data.isEmpty) {
    return const {};
  }
  final scoreContext = ConnectivityScoreContext.fromStats(stats);
  return {
    for (final name in stats.data.keys)
      name: scoreContext.summaryFor(name).effectiveDelayMs.round(),
  };
});

List<Proxy> applyConnectivityOrderToGroup(
  Group group,
  ConnectivityStatsFile stats, {
  bool enabled = false,
  List<String> customRegionOrder = defaultCustomProxyOrder,
  DateTime? now,
}) {
  if (!enabled || !group.type.isComputedSelected) {
    return group.all;
  }
  return sortProxiesByConnectivity(
    proxies: group.all,
    stats: stats,
    now: now,
    customRegionOrder: customRegionOrder,
    preserveDirectFirst: group.name == 'Direct',
  );
}

List<Group> applyConnectivityOrderToGroups(
  List<Group> groups,
  ConnectivityStatsFile stats, {
  bool enabled = false,
  List<String> customRegionOrder = defaultCustomProxyOrder,
  DateTime? now,
}) {
  if (!enabled) {
    return groups;
  }
  return [
    for (final group in groups)
      group.type.isComputedSelected
          ? group.copyWith(
              all: applyConnectivityOrderToGroup(
                group,
                stats,
                enabled: true,
                customRegionOrder: customRegionOrder,
                now: now,
              ),
            )
          : group,
  ];
}

Future<void> syncLiveConnectivityOrderToCore(
  CoreHandlerInterface core,
  List<Group> groups,
  ConnectivityStatsFile stats, {
  List<String> customRegionOrder = defaultCustomProxyOrder,
  DateTime? now,
}) async {
  for (final group in groups) {
    if (!group.type.isComputedSelected || group.all.length <= 1) {
      continue;
    }
    final sorted = applyConnectivityOrderToGroup(
      group,
      stats,
      enabled: true,
      customRegionOrder: customRegionOrder,
      now: now,
    );
    final names = [for (final proxy in sorted) proxy.name];
    final currentNames = [for (final proxy in group.all) proxy.name];
    var changed = false;
    for (var i = 0; i < names.length; i++) {
      if (names[i] != currentNames[i]) {
        changed = true;
        break;
      }
    }
    if (!changed) {
      continue;
    }
    try {
      await core.reorderGroupProxies(groupName: group.name, proxies: names);
    } catch (e) {
      commonPrint.log(
        'reorderGroupProxies(${group.name}) failed: $e',
        logLevel: LogLevel.warning,
      );
    }
  }
}
