import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const globalScriptIdPrefKey = 'diy.scripts.globalScriptId';

/// Resolves the effective script ID for a profile:
/// - Custom profiles build directly from structured UI entities.
/// - Per-profile `scriptId` wins when explicitly assigned.
/// - Managed `clash-runtime.yaml` consumer profile never re-runs Global Script.
/// - Otherwise falls back to [globalScriptId].
int? resolveEffectiveScriptId({
  required Profile? profile,
  required int? globalScriptId,
  required int? managedRuntimeProfileId,
}) {
  if (profile == null || profile.type == ProfileType.custom) {
    return null;
  }
  if (profile.scriptId != null) {
    return profile.scriptId;
  }
  if ((managedRuntimeProfileId != null &&
          profile.id == managedRuntimeProfileId) ||
      profile.label == 'clash-runtime.yaml') {
    return null;
  }
  return globalScriptId;
}

class GlobalScriptIdNotifier extends Notifier<int?> {
  var _mutated = false;

  @override
  int? build() {
    _mutated = false;
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final saved = prefs.getInt(globalScriptIdPrefKey);
      if (saved != null && state != saved) {
        state = saved;
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setScriptId(int? id) async {
    _mutated = true;
    state = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id == null) {
        await prefs.remove(globalScriptIdPrefKey);
      } else {
        await prefs.setInt(globalScriptIdPrefKey, id);
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }
}

final globalScriptIdProvider = NotifierProvider<GlobalScriptIdNotifier, int?>(
  GlobalScriptIdNotifier.new,
);

class MergeInclusionNotifier extends Notifier<Map<int, bool>> {
  var _mutated = false;

  @override
  Map<int, bool> build() {
    _mutated = false;
    unawaited(_restore());
    return const {};
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(mergeInclusionPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final parsed = <int, bool>{};
      for (final entry in decoded.entries) {
        final id = int.tryParse(entry.key.toString());
        if (id != null && entry.value is bool) {
          parsed[id] = entry.value as bool;
        }
      }
      state = parsed;
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(Map<int, bool> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = {
        for (final entry in next.entries) entry.key.toString(): entry.value,
      };
      await prefs.setString(mergeInclusionPrefKey, json.encode(encoded));
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  bool isIncluded(int profileId) => state[profileId] != false;

  Future<void> setIncluded(int profileId, bool included) async {
    _mutated = true;
    final next = <int, bool>{...state, profileId: included};
    state = next;
    await _persist(next);
  }

  Future<void> toggle(int profileId) =>
      setIncluded(profileId, !isIncluded(profileId));

  Future<void> remove(int profileId) async {
    if (!state.containsKey(profileId)) return;
    _mutated = true;
    final next = Map<int, bool>.from(state)..remove(profileId);
    state = next;
    await _persist(next);
  }
}

final mergeInclusionProvider =
    NotifierProvider<MergeInclusionNotifier, Map<int, bool>>(
      MergeInclusionNotifier.new,
    );

class GlobalUpdateSettings {
  final bool enabled;
  final int hours;

  const GlobalUpdateSettings({
    this.enabled = false,
    this.hours = defaultGlobalUpdateHours,
  });

  GlobalUpdateSettings copyWith({bool? enabled, int? hours}) {
    return GlobalUpdateSettings(
      enabled: enabled ?? this.enabled,
      hours: hours ?? this.hours,
    );
  }
}

class GlobalUpdateSettingsNotifier extends Notifier<GlobalUpdateSettings> {
  var _mutated = false;

  @override
  GlobalUpdateSettings build() {
    _mutated = false;
    unawaited(_restore());
    return const GlobalUpdateSettings();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final enabled = prefs.getBool(globalUpdateEnabledPrefKey) ?? false;
      final rawHours =
          prefs.getInt(globalUpdateHoursPrefKey) ?? defaultGlobalUpdateHours;
      state = GlobalUpdateSettings(
        enabled: enabled,
        hours: normalizeGlobalUpdateHours(rawHours),
      );
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setSettings({bool? enabled, int? hours}) async {
    _mutated = true;
    final next = GlobalUpdateSettings(
      enabled: enabled ?? state.enabled,
      hours: normalizeGlobalUpdateHours(hours ?? state.hours),
    );
    state = next;
    if (next.enabled) {
      _disablePerProfileAutoUpdate();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(globalUpdateEnabledPrefKey, next.enabled);
      await prefs.setInt(globalUpdateHoursPrefKey, next.hours);
      await prefs.remove(globalUpdateNextAtPrefKey);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  void _disablePerProfileAutoUpdate() {
    try {
      if (!ref.exists(profilesProvider)) {
        return;
      }
      final profiles = ref.read(profilesProvider);
      final notifier = ref.read(profilesProvider.notifier);
      for (final profile in profiles) {
        if (profile.type == ProfileType.url && profile.autoUpdate) {
          notifier.put(profile.copyWith(autoUpdate: false));
        }
      }
    } catch (_) {
      // Ignored in isolated provider tests without database bindings.
    }
  }
}

final globalUpdateSettingsProvider =
    NotifierProvider<GlobalUpdateSettingsNotifier, GlobalUpdateSettings>(
      GlobalUpdateSettingsNotifier.new,
    );

class DiyProfilesActionNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  Future<MergeProfileResult> mergeSelectedProfiles({
    bool triggerUpload = true,
    Map<int, bool>? inclusionOverride,
  }) async {
    final profiles = ref.read(profilesProvider);
    final Map<int, bool> inclusion =
        inclusionOverride ?? ref.read(mergeInclusionProvider);
    final targetProfile = findMergeTargetProfile(profiles);
    if (targetProfile == null) {
      throw const MessageException('No local target profile found');
    }
    final sourcesProfiles = selectMergeSourceProfiles(profiles, inclusion);
    if (sourcesProfiles.isEmpty) {
      throw const MessageException(
        'No remote subscriptions selected for merging',
      );
    }

    final targetId = targetProfile.id.toString();
    final targetPath = await appPath.getProfilePath(targetId);
    final targetRaw = await File(targetPath).readAsString();
    final sources = <MergeSourceInput>[];
    for (final src in sourcesProfiles) {
      final srcPath = await appPath.getProfilePath(src.id.toString());
      final srcFile = File(srcPath);
      if (!await srcFile.exists()) continue;
      sources.add(
        MergeSourceInput(
          label: src.realLabel,
          rawYaml: await srcFile.readAsString(),
        ),
      );
    }
    final stats =
        ref.read(connectivityStatsProvider).asData?.value ??
        ConnectivityStatsFile.empty;
    final merged = mergeSubscriptionYamls(
      targetYamlRaw: targetRaw,
      sources: sources,
      stats: stats,
      customRegionOrder: ref.read(customRegionOrderProvider),
    );

    final core = ref.read(coreHandlerProvider);
    final mergedBytes = Uint8List.fromList(utf8.encode(merged.yaml));
    final tempFile = File(await appPath.tempFilePath);
    await tempFile.parent.create(recursive: true);
    await tempFile.writeAsBytes(mergedBytes, flush: true);
    try {
      final issue = await core.validateProfile(
        tempFile.path,
        targetProfile.ageSecretKey,
      );
      if (issue != null) {
        throw MessageException(issue);
      }
    } finally {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }

    final rotation = planLocalBackupRotation(ref.read(profilesProvider));
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final profilesNotifier = ref.read(profilesProvider.notifier);
    for (final id in rotation.deleteIds) {
      await profilesAction.deleteProfile(id);
    }
    if (rotation.renameTo0Id != null) {
      final p0 = ref.read(profilesProvider).getProfile(rotation.renameTo0Id);
      if (p0 != null) {
        profilesNotifier.put(p0.copyWith(label: 'Local-backup-0'));
      }
    }
    if (rotation.renameTo1Id != null) {
      final p1 = ref.read(profilesProvider).getProfile(rotation.renameTo1Id);
      if (p1 != null) {
        profilesNotifier.put(p1.copyWith(label: 'Local-backup-1'));
      }
    }
    final backup = Profile.normal(label: 'Local-backup-2');
    final backupPath = await appPath.getProfilePath(backup.id.toString());
    final backupFile = File(backupPath);
    await backupFile.parent.create(recursive: true);
    await backupFile.writeAsString(targetRaw, flush: true);
    profilesNotifier.put(backup.copyWith(lastUpdateDate: DateTime.now()));

    final updatedTarget = await targetProfile.saveFile(
      mergedBytes,
      validate: (_, _) async => null,
    );
    profilesNotifier.put(updatedTarget);
    final activationNotifier = ref.read(diyProfileActivationProvider.notifier);
    if (updatedTarget.id == ref.read(currentProfileIdProvider)) {
      final applied = await ref
          .read(setupActionProvider.notifier)
          .applyProfile(force: true);
      if (applied) {
        await activationNotifier.markActivated(updatedTarget.id);
      } else {
        await activationNotifier.markActivationFailed(
          updatedTarget.id,
          'Failed to activate merged profile',
        );
      }
    } else {
      await activationNotifier.markActivated(updatedTarget.id);
    }
    if (triggerUpload && ref.read(davSettingProvider) != null) {
      try {
        await ref.read(diySyncActionProvider.notifier).uploadRuntimeYamlNow();
      } catch (e) {
        commonPrint.log(
          'post-merge runtime yaml upload failed: $e',
          logLevel: LogLevel.warning,
        );
      }
    }
    return merged;
  }

  Future<MergeProfileResult> setMergeInclusionAndMerge(
    int profileId,
    bool included,
  ) async {
    await ref
        .read(mergeInclusionProvider.notifier)
        .setIncluded(profileId, included);
    final updatedInclusion = {
      ...ref.read(mergeInclusionProvider),
      profileId: included,
    };
    return mergeSelectedProfiles(inclusionOverride: updatedInclusion);
  }

  Future<MergeProfileResult> updateAllRemoteAndMerge() async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final remoteIds = [
      for (final p in ref.read(profilesProvider))
        if (p.type == ProfileType.url) p.id,
    ];
    for (final id in remoteIds) {
      final profile = ref.read(profilesProvider).getProfile(id);
      if (profile == null) continue;
      try {
        await profilesAction.updateProfile(profile, showLoading: true);
      } catch (e) {
        commonPrint.log(
          'remote update failed for ${profile.realLabel}: $e',
          logLevel: LogLevel.warning,
        );
      }
    }
    return mergeSelectedProfiles();
  }

  Future<void> runGlobalUpdateIfDue({DateTime? now}) async {
    final settings = ref.read(globalUpdateSettingsProvider);
    if (!settings.enabled) return;
    final currentTime = now ?? DateTime.now();
    var nextAtMs = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      nextAtMs = prefs.getInt(globalUpdateNextAtPrefKey) ?? 0;
      final decision = evaluateGlobalUpdateSchedule(
        enabled: settings.enabled,
        intervalHours: settings.hours,
        nextUpdateAtMs: nextAtMs,
        nowMs: currentTime.millisecondsSinceEpoch,
      );
      await prefs.setInt(globalUpdateNextAtPrefKey, decision.nextDeadlineMs);
      if (!decision.shouldRunNow) return;
    } catch (_) {
      return;
    }
    try {
      await updateAllRemoteAndMerge();
    } catch (e) {
      commonPrint.log(
        'global scheduled merge failed: $e',
        logLevel: LogLevel.warning,
      );
    }
  }
}

final diyProfilesActionProvider =
    NotifierProvider<DiyProfilesActionNotifier, bool>(
      DiyProfilesActionNotifier.new,
    );
