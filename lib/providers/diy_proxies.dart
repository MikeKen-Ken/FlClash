import 'dart:async';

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

List<Proxy> applyConnectivityOrderToGroup(
  Group group,
  ConnectivityStatsFile stats, {
  bool enabled = false,
  DateTime? now,
}) {
  if (!enabled || !group.type.isComputedSelected) {
    return group.all;
  }
  return sortProxiesByConnectivity(
    proxies: group.all,
    stats: stats,
    now: now,
    preserveDirectFirst: group.name == 'Direct',
  );
}

List<Group> applyConnectivityOrderToGroups(
  List<Group> groups,
  ConnectivityStatsFile stats, {
  bool enabled = false,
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
