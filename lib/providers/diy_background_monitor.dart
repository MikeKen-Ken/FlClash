import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const autoProbeEnabledPrefKey = 'diy.autoProbe.enabled';
const autoProbeIntervalPrefKey = 'diy.autoProbe.intervalSeconds';
const fallbackNotifyEnabledPrefKey = 'diy.fallbackNotify.enabled';
const autoProbeIntervalPresetsSeconds = [30, 60, 120, 300];

abstract final class DiyMonitorGuard {
  static const suppressionWindow = Duration(seconds: 60);
  static DateTime? _suppressedUntil;

  static void markModeChanged({DateTime? now}) {
    _suppressedUntil = (now ?? DateTime.now()).add(suppressionWindow);
  }

  static bool isSuppressed({DateTime? now}) {
    final until = _suppressedUntil;
    if (until == null) return false;
    return (now ?? DateTime.now()).isBefore(until);
  }

  static void resetForTest() {
    _suppressedUntil = null;
  }
}

class BackgroundMonitorSettings {
  final bool autoProbeEnabled;
  final int intervalSeconds;
  final bool fallbackNotifyEnabled;

  const BackgroundMonitorSettings({
    this.autoProbeEnabled = false,
    this.intervalSeconds = 60,
    this.fallbackNotifyEnabled = true,
  });

  BackgroundMonitorSettings copyWith({
    bool? autoProbeEnabled,
    int? intervalSeconds,
    bool? fallbackNotifyEnabled,
  }) {
    return BackgroundMonitorSettings(
      autoProbeEnabled: autoProbeEnabled ?? this.autoProbeEnabled,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      fallbackNotifyEnabled:
          fallbackNotifyEnabled ?? this.fallbackNotifyEnabled,
    );
  }
}

class BackgroundMonitorSettingsNotifier
    extends Notifier<BackgroundMonitorSettings> {
  var _mutated = false;

  @override
  BackgroundMonitorSettings build() {
    _mutated = false;
    unawaited(_restore());
    return const BackgroundMonitorSettings();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final autoProbe = prefs.getBool(autoProbeEnabledPrefKey) ?? false;
      final rawInterval = prefs.getInt(autoProbeIntervalPrefKey) ?? 60;
      final interval = autoProbeIntervalPresetsSeconds.contains(rawInterval)
          ? rawInterval
          : 60;
      final fallbackNotify =
          prefs.getBool(fallbackNotifyEnabledPrefKey) ?? true;
      state = BackgroundMonitorSettings(
        autoProbeEnabled: autoProbe,
        intervalSeconds: interval,
        fallbackNotifyEnabled: fallbackNotify,
      );
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> update({
    bool? autoProbeEnabled,
    int? intervalSeconds,
    bool? fallbackNotifyEnabled,
  }) async {
    _mutated = true;
    final nextInterval =
        intervalSeconds != null &&
            autoProbeIntervalPresetsSeconds.contains(intervalSeconds)
        ? intervalSeconds
        : state.intervalSeconds;
    final next = BackgroundMonitorSettings(
      autoProbeEnabled: autoProbeEnabled ?? state.autoProbeEnabled,
      intervalSeconds: nextInterval,
      fallbackNotifyEnabled:
          fallbackNotifyEnabled ?? state.fallbackNotifyEnabled,
    );
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(autoProbeEnabledPrefKey, next.autoProbeEnabled);
      await prefs.setInt(autoProbeIntervalPrefKey, next.intervalSeconds);
      await prefs.setBool(
        fallbackNotifyEnabledPrefKey,
        next.fallbackNotifyEnabled,
      );
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }
}

final backgroundMonitorSettingsProvider =
    NotifierProvider<
      BackgroundMonitorSettingsNotifier,
      BackgroundMonitorSettings
    >(BackgroundMonitorSettingsNotifier.new);

/// Follows selected/active proxy group hops until a leaf node is reached.
({Proxy proxy, String? testUrl})? resolveActiveLeafProxy(
  List<Group> groups,
  Map<String, String> selectedMap,
) {
  Group? currentGroup;
  for (final group in groups) {
    if (group.hidden != true) {
      currentGroup = group;
      break;
    }
  }
  currentGroup ??= groups.firstOrNull;
  if (currentGroup == null) {
    return null;
  }

  final visited = <String>{};
  while (currentGroup != null && visited.add(currentGroup.name)) {
    final targetName =
        (selectedMap[currentGroup.name]?.trim().isNotEmpty == true
                ? selectedMap[currentGroup.name]
                : currentGroup.now)
            ?.trim() ??
        '';
    if (targetName.isEmpty) {
      return null;
    }
    final nextGroup = groups.getGroup(targetName);
    if (nextGroup != null) {
      currentGroup = nextGroup;
      continue;
    }
    for (final item in currentGroup.all) {
      if (item.name == targetName) {
        return (proxy: item, testUrl: currentGroup.testUrl);
      }
    }
    return null;
  }
  return null;
}

/// Detects unpinned Fallback/URLTest automatic node switches across snapshots.
List<({String groupName, String fromProxy, String toProxy})>
detectFallbackSwitches({
  required List<Group> previousGroups,
  required List<Group> nextGroups,
  required Map<String, String> selectedMap,
}) {
  if (previousGroups.isEmpty || nextGroups.isEmpty) {
    return const [];
  }
  final previousNow = <String, String>{
    for (final group in previousGroups)
      if (group.now != null && group.now!.isNotEmpty) group.name: group.now!,
  };
  final switches = <({String groupName, String fromProxy, String toProxy})>[];
  for (final group in nextGroups) {
    if (!group.type.isComputedSelected) {
      continue;
    }
    if ((selectedMap[group.name] ?? '').trim().isNotEmpty) {
      continue;
    }
    final prev = previousNow[group.name];
    final next = group.now?.trim() ?? '';
    if (prev != null && prev.isNotEmpty && next.isNotEmpty && prev != next) {
      switches.add((groupName: group.name, fromProxy: prev, toProxy: next));
    }
  }
  return switches;
}

class DiyBackgroundMonitor extends ConsumerStatefulWidget {
  const DiyBackgroundMonitor({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DiyBackgroundMonitor> createState() =>
      _DiyBackgroundMonitorState();
}

class _DiyBackgroundMonitorState extends ConsumerState<DiyBackgroundMonitor>
    with WidgetsBindingObserver {
  Timer? _probeTimer;
  var _isForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    ref.listenManual(backgroundMonitorSettingsProvider, (_, _) {
      _rescheduleProbe();
    });
    ref.listenManual(
      patchClashConfigProvider.select(
        (state) => (state.mode, state.tun.enable),
      ),
      (_, _) => DiyMonitorGuard.markModeChanged(),
    );
    ref.listenManual(
      diySessionProvider.select((state) => state.offlineMode),
      (_, _) => DiyMonitorGuard.markModeChanged(),
    );
    ref.listenManual(
      currentProfileIdProvider,
      (_, _) => DiyMonitorGuard.markModeChanged(),
    );
    ref.listenManual(groupsProvider, (prev, next) {
      if (!ref.read(backgroundMonitorSettingsProvider).fallbackNotifyEnabled ||
          DiyMonitorGuard.isSuppressed()) {
        return;
      }
      final selectedMap = ref.read(selectedMapProvider);
      final switches = detectFallbackSwitches(
        previousGroups: prev ?? const [],
        nextGroups: next,
        selectedMap: selectedMap,
      );
      for (final sw in switches) {
        dialogs.showBanner(
          '${sw.groupName}: ${sw.fromProxy} → ${sw.toProxy}',
          level: BannerLevel.info,
        );
      }
    });
    _rescheduleProbe();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final nextForeground = state == AppLifecycleState.resumed;
    if (_isForeground == nextForeground) return;
    _isForeground = nextForeground;
    _rescheduleProbe();
  }

  void _rescheduleProbe() {
    _probeTimer?.cancel();
    _probeTimer = null;
    final settings = ref.read(backgroundMonitorSettingsProvider);
    if (!settings.autoProbeEnabled || !_isForeground) {
      return;
    }
    _probeTimer = Timer.periodic(
      Duration(seconds: settings.intervalSeconds),
      (_) => _probeOnce(),
    );
  }

  void _probeOnce() {
    if (!mounted || !_isForeground) return;
    if (ref.read(coreStatusProvider) != CoreStatus.connected) return;
    if (ref.read(suspendProvider)) return;
    final leaf = resolveActiveLeafProxy(
      ref.read(groupsProvider),
      ref.read(selectedMapProvider),
    );
    if (leaf == null) return;
    unawaited(
      ref
          .read(proxiesActionProvider.notifier)
          .proxyDelayTest(leaf.proxy, leaf.testUrl),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _probeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
