import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DelayConcurrencyNotifier extends Notifier<int> {
  var _mutated = false;
  var _hasCustomSelection = false;

  bool get hasCustomSelection => _hasCustomSelection;

  @override
  int build() {
    _mutated = false;
    _hasCustomSelection = false;
    unawaited(_restore());
    return defaultDelayConcurrencyPreset;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final saved = prefs.getInt(delayConcurrencyPrefKey);
      if (saved != null && delayConcurrencyPresets.contains(saved)) {
        _hasCustomSelection = true;
        state = saved;
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setConcurrency(int value) async {
    if (!delayConcurrencyPresets.contains(value)) return;
    _mutated = true;
    _hasCustomSelection = true;
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(delayConcurrencyPrefKey, value);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }
}

final delayConcurrencyProvider =
    NotifierProvider<DelayConcurrencyNotifier, int>(
      DelayConcurrencyNotifier.new,
    );

class SlowNodeThresholdNotifier extends Notifier<int> {
  var _mutated = false;

  @override
  int build() {
    _mutated = false;
    unawaited(_restore());
    return 0;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final saved = prefs.getInt(slowNodeThresholdPrefKey);
      if (saved != null && slowNodeThresholdPresetsMs.contains(saved)) {
        state = saved;
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setThresholdMs(int value) async {
    if (!slowNodeThresholdPresetsMs.contains(value)) return;
    _mutated = true;
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(slowNodeThresholdPrefKey, value);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }
}

final slowNodeThresholdProvider =
    NotifierProvider<SlowNodeThresholdNotifier, int>(
      SlowNodeThresholdNotifier.new,
    );

class SiteProbeResultsNotifier extends Notifier<List<SiteProbeResult>> {
  @override
  List<SiteProbeResult> build() => const [];

  Future<List<SiteProbeResult>> testAllSites() async {
    final futures = [
      for (final target in siteConnectivityTargets)
        probeSiteLatency(target.name, target.url),
    ];
    final results = await Future.wait(futures);
    state = results;
    return results;
  }
}

final siteProbeResultsProvider =
    NotifierProvider<SiteProbeResultsNotifier, List<SiteProbeResult>>(
      SiteProbeResultsNotifier.new,
    );
