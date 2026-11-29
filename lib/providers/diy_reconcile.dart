import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract final class DiySetupReconciler {
  static var _ranStartupProbe = false;

  static void resetStartupProbeForTest() {
    _ranStartupProbe = false;
  }

  static Future<void> onProfileApplied(Ref ref) async {
    final profiles = ref.read(profilesProvider);
    final lockedTarget = findMergeTargetProfile(profiles);
    if (lockedTarget != null &&
        ref.read(currentProfileIdProvider) != lockedTarget.id) {
      ref.read(currentProfileIdProvider.notifier).value = lockedTarget.id;
    }

    final session = ref.read(diySessionProvider);
    final lanPolicy = ref.read(lanDevicePolicyProvider);
    final outboundMode = ref.read(patchClashConfigProvider).mode;
    final needsSessionOverlay =
        session.rules.isNotEmpty ||
        session.offlineMode ||
        outboundMode != Mode.rule ||
        !session.adsBlockEnabled ||
        lanPolicy.maxDevices > 0 ||
        lanPolicy.blockedDevices.isNotEmpty;
    if (needsSessionOverlay && ref.read(currentProfileIdProvider) != null) {
      try {
        await ref.read(diySessionProvider.notifier).applyHotRules();
      } catch (error) {
        commonPrint.log(
          'post-apply session rules overlay failed: $error',
          logLevel: LogLevel.warning,
        );
      }
    }

    final groups = ref.read(groupsProvider);
    if (ref.read(connectivitySortEnabledProvider) && groups.isNotEmpty) {
      final stats =
          ref.read(connectivityStatsProvider).asData?.value ??
          ConnectivityStatsFile.empty;
      await syncLiveConnectivityOrderToCore(
        ref.read(coreHandlerProvider),
        groups,
        stats,
        customRegionOrder: ref.read(customRegionOrderProvider),
      );
    }

    if (!_ranStartupProbe && groups.isNotEmpty) {
      _ranStartupProbe = true;
      final firstVisible =
          groups.where((g) => g.hidden != true).firstOrNull ?? groups.first;
      unawaited(
        ref
            .read(proxiesActionProvider.notifier)
            .delayTestPageGroup(firstVisible.name, matchSearch: false),
      );
    }
  }
}
