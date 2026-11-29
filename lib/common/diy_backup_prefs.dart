import 'package:fl_clash/common/auto_backup_schedule.dart';
import 'package:fl_clash/common/delay_toolkit.dart';
import 'package:fl_clash/common/lan_security.dart';
import 'package:fl_clash/common/profile_global_update.dart';
import 'package:fl_clash/common/profile_merge.dart';
import 'package:fl_clash/common/profile_meta.dart';
import 'package:fl_clash/common/proxy_region.dart';
import 'package:fl_clash/common/runtime_yaml_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class DiyBackupPreferences {
  static const List<String> allKeys = [
    mergeInclusionPrefKey,
    diyProfileMetaPrefKey,
    diyProfileActivationPrefKey,
    globalUpdateEnabledPrefKey,
    globalUpdateHoursPrefKey,
    customProxyOrderPrefKey,
    'diy.connectivitySortEnabled',
    'diy.scripts.globalScriptId',
    'diy.lan.runtimeOverrides',
    runtimeYamlAutoIntervalPrefKey,
    runtimeYamlManagedProfilePrefKey,
    lanDevicePolicyPrefKey,
    'diy.session.adsBlockEnabled',
    delayConcurrencyPrefKey,
    slowNodeThresholdPrefKey,
    'diy.autoProbe.enabled',
    'diy.autoProbe.intervalSeconds',
    'diy.fallbackNotify.enabled',
    autoBackupEnabledPrefKey,
    autoBackupHoursPrefKey,
  ];

  static Future<Map<String, Object?>> exportFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final out = <String, Object?>{};
      for (final key in allKeys) {
        final value = prefs.get(key);
        if (value is bool ||
            value is int ||
            value is double ||
            value is String) {
          out[key] = value;
        }
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static Future<void> restoreToPrefs(Object? rawMap) async {
    if (rawMap is! Map) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in allKeys) {
        if (!rawMap.containsKey(key)) continue;
        final value = rawMap[key];
        if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is String) {
          await prefs.setString(key, value);
        }
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }
}
