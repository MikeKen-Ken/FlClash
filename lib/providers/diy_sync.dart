import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef ProfilePathResolver = Future<String> Function(int profileId);
typedef ProfileValidator =
    Future<String?> Function(String path, String ageSecretKey);
typedef OwnedProfileIdSaver = Future<void> Function(int? ownedProfileId);

Future<int?> _readIntPref(String key) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(key);
  } catch (_) {
    return null;
  }
}

Future<void> _writeIntPref(String key, int? value) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setInt(key, value);
    }
  } catch (_) {
    // Ignored in tests without platform SharedPreferences bindings.
  }
}

Future<String?> _readStringPref(String key) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  } catch (_) {
    return null;
  }
}

Future<void> _writeStringPref(String key, String value) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  } catch (_) {
    // Ignored in tests without platform SharedPreferences bindings.
  }
}

/// Validates and activates runtime YAML in a dedicated managed local profile
/// slot, rolling back both metadata and file bytes on failure (ADR-003).
Future<Profile> importAndActivateRuntimeYaml({
  required String yamlContent,
  required List<Profile> profiles,
  required int? currentProfileId,
  required int? ownedProfileId,
  required ProfileValidator validateProfile,
  required ProfilePathResolver resolveProfilePath,
  required Future<String> Function() createTempFilePath,
  required void Function(Profile profile) putProfile,
  required Future<void> Function(int id) deleteProfile,
  required void Function(int? id) setCurrentProfileId,
  required Future<bool> Function() applyProfile,
  required OwnedProfileIdSaver saveOwnedProfileId,
}) async {
  final validatedText = validateRuntimeYamlBytes(
    Uint8List.fromList(utf8.encode(yamlContent)),
  );
  final bytes = Uint8List.fromList(utf8.encode(validatedText));

  Profile? owned;
  if (ownedProfileId != null) {
    owned = profiles.getProfile(ownedProfileId);
  }
  Profile? reusableOwned;
  if (owned != null && owned.type == ProfileType.file) {
    reusableOwned = owned;
  }
  final target = reusableOwned ?? Profile.normal(label: 'clash-runtime.yaml');

  final targetPath = await resolveProfilePath(target.id);
  final targetFile = File(targetPath);
  Uint8List? previousBytes;
  if (reusableOwned != null && await targetFile.exists()) {
    previousBytes = await targetFile.readAsBytes();
  }

  final tempFile = File(await createTempFilePath());
  await tempFile.parent.create(recursive: true);
  await tempFile.writeAsBytes(bytes, flush: true);
  try {
    final issue = await validateProfile(tempFile.path, target.ageSecretKey);
    if (issue != null) {
      throw MessageException(issue);
    }
    await targetFile.parent.create(recursive: true);
    await tempFile.copy(targetFile.path);
  } finally {
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
  }

  final updatedTarget = target.copyWith(
    label: target.label.isEmpty ? 'clash-runtime.yaml' : target.label,
    autoUpdate: false,
    lastUpdateDate: DateTime.now(),
  );

  try {
    putProfile(updatedTarget);
    setCurrentProfileId(updatedTarget.id);
    final applied = await applyProfile();
    if (!applied) {
      throw const MessageException('Failed to activate runtime YAML profile');
    }
    await saveOwnedProfileId(updatedTarget.id);
    return updatedTarget;
  } catch (_) {
    setCurrentProfileId(currentProfileId);
    if (reusableOwned != null) {
      putProfile(reusableOwned);
      if (previousBytes != null) {
        await targetFile.parent.create(recursive: true);
        await targetFile.writeAsBytes(previousBytes, flush: true);
      } else if (await targetFile.exists()) {
        await targetFile.delete();
      }
    } else {
      await deleteProfile(target.id);
    }
    rethrow;
  }
}

class ManagedRuntimeProfileIdNotifier extends Notifier<int?> {
  var _mutated = false;

  @override
  int? build() {
    _mutated = false;
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    final saved = await _readIntPref(runtimeYamlManagedProfilePrefKey);
    if (!ref.mounted || _mutated) return;
    if (state != saved) {
      state = saved;
    }
  }

  Future<void> setOwnedProfileId(int? id) async {
    _mutated = true;
    state = id;
    await _writeIntPref(runtimeYamlManagedProfilePrefKey, id);
  }
}

final managedRuntimeProfileIdProvider =
    NotifierProvider<ManagedRuntimeProfileIdNotifier, int?>(
      ManagedRuntimeProfileIdNotifier.new,
    );

class AutoBackupSettings {
  final bool enabled;
  final int hours;
  final int? lastSuccessAtMs;

  const AutoBackupSettings({
    this.enabled = false,
    this.hours = defaultAutoBackupHours,
    this.lastSuccessAtMs,
  });

  AutoBackupSettings copyWith({
    bool? enabled,
    int? hours,
    int? Function()? lastSuccessAtMs,
  }) {
    return AutoBackupSettings(
      enabled: enabled ?? this.enabled,
      hours: hours ?? this.hours,
      lastSuccessAtMs: lastSuccessAtMs != null
          ? lastSuccessAtMs()
          : this.lastSuccessAtMs,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AutoBackupSettings &&
            other.enabled == enabled &&
            other.hours == hours &&
            other.lastSuccessAtMs == lastSuccessAtMs;
  }

  @override
  int get hashCode => Object.hash(enabled, hours, lastSuccessAtMs);
}

class AutoBackupSettingsNotifier extends Notifier<AutoBackupSettings> {
  var _mutated = false;

  @override
  AutoBackupSettings build() {
    _mutated = false;
    unawaited(_restore());
    return const AutoBackupSettings();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final enabled = prefs.getBool(autoBackupEnabledPrefKey) ?? false;
      final hours = normalizeAutoBackupHours(
        prefs.getInt(autoBackupHoursPrefKey) ?? defaultAutoBackupHours,
      );
      final lastAt = prefs.getInt(autoBackupLastAtPrefKey);
      state = AutoBackupSettings(
        enabled: enabled,
        hours: hours,
        lastSuccessAtMs: lastAt != null && lastAt > 0 ? lastAt : null,
      );
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> setSettings({bool? enabled, int? hours}) async {
    _mutated = true;
    final next = state.copyWith(
      enabled: enabled,
      hours: hours != null ? normalizeAutoBackupHours(hours) : null,
    );
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(autoBackupEnabledPrefKey, next.enabled);
      await prefs.setInt(autoBackupHoursPrefKey, next.hours);
      await prefs.remove(autoBackupNextAtPrefKey);
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> markSuccess(DateTime at) async {
    final ms = at.millisecondsSinceEpoch;
    state = state.copyWith(lastSuccessAtMs: () => ms);
    await _writeIntPref(autoBackupLastAtPrefKey, ms);
  }
}

final autoBackupSettingsProvider =
    NotifierProvider<AutoBackupSettingsNotifier, AutoBackupSettings>(
      AutoBackupSettingsNotifier.new,
    );

class RuntimeYamlAutoIntervalNotifier
    extends Notifier<RuntimeYamlAutoDownloadInterval> {
  var _mutated = false;

  @override
  RuntimeYamlAutoDownloadInterval build() {
    _mutated = false;
    unawaited(_restore());
    return RuntimeYamlAutoDownloadInterval.off;
  }

  Future<void> _restore() async {
    final raw = await _readStringPref(runtimeYamlAutoIntervalPrefKey);
    if (!ref.mounted || _mutated) return;
    final restored = RuntimeYamlAutoDownloadInterval.fromStorage(raw);
    if (state != restored) {
      state = restored;
    }
  }

  Future<void> setInterval(RuntimeYamlAutoDownloadInterval value) async {
    _mutated = true;
    state = value;
    await _writeStringPref(runtimeYamlAutoIntervalPrefKey, value.storageKey);
  }
}

final runtimeYamlAutoIntervalProvider =
    NotifierProvider<
      RuntimeYamlAutoIntervalNotifier,
      RuntimeYamlAutoDownloadInterval
    >(RuntimeYamlAutoIntervalNotifier.new);

const _runtimeLastAutoPrefKey = 'diy.runtimeYamlLastAutoDownloadAt';
const _connectivitySyncIntervalMs = 24 * 60 * 60 * 1000;

class DiySyncActionNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> runScheduledSyncIfDue({DateTime? now}) async {
    final dav = ref.read(davSettingProvider);
    if (dav == null) return;
    try {
      validateWebDavHttpsProps(dav);
    } catch (_) {
      return;
    }
    final currentTime = now ?? DateTime.now();
    try {
      final homeDir = await appPath.homeDirPath;
      final state = await loadConnectivitySyncState(homeDir, now: currentTime);
      final elapsed = currentTime.millisecondsSinceEpoch - state.lastSyncAt;
      final dueForStats =
          state.lastSyncAt <= 0 || elapsed >= _connectivitySyncIntervalMs;
      if (dueForStats) {
        await syncConnectivityStatsNow();
      }
    } catch (e) {
      commonPrint.log(
        'scheduled connectivity sync failed: $e',
        logLevel: LogLevel.warning,
      );
    }

    final interval = ref.read(runtimeYamlAutoIntervalProvider);
    final duration = interval.duration;
    if (duration == null) return;
    final lastAt = await _readIntPref(_runtimeLastAutoPrefKey) ?? 0;
    final elapsedMs = currentTime.millisecondsSinceEpoch - lastAt;
    if (lastAt > 0 && elapsedMs < duration.inMilliseconds) {
      return;
    }
    try {
      await downloadRuntimeYamlNow();
      await _writeIntPref(
        _runtimeLastAutoPrefKey,
        currentTime.millisecondsSinceEpoch,
      );
    } catch (e) {
      commonPrint.log(
        'scheduled runtime yaml download failed: $e',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<ConnectivitySyncResult> syncConnectivityStatsNow({
    WebDavTransferClient? clientOverride,
  }) async {
    final WebDavTransferClient client;
    if (clientOverride != null) {
      client = clientOverride;
    } else {
      final dav = validateWebDavHttpsProps(ref.read(davSettingProvider));
      client = DAVClient(dav).transport;
    }
    final homeDir = await appPath.homeDirPath;
    final result = await syncConnectivityStats(
      client: client,
      homeDir: homeDir,
    );
    ref.invalidate(connectivityStatsProvider);
    if (ref.read(connectivitySortEnabledProvider)) {
      final stats = await loadConnectivityStats(homeDir);
      final core = ref.read(coreHandlerProvider);
      final groups = ref.read(groupsProvider);
      await syncLiveConnectivityOrderToCore(
        core,
        groups,
        stats,
        customRegionOrder: ref.read(customRegionOrderProvider),
      );
    }
    return result;
  }

  Future<void> clearConnectivityStatsNow() async {
    final homeDir = await appPath.homeDirPath;
    await resetConnectivityStats(homeDir);
    ref.invalidate(connectivityStatsProvider);
  }

  Future<void> uploadRuntimeYamlNow({
    WebDavTransferClient? clientOverride,
  }) async {
    final WebDavTransferClient client;
    if (clientOverride != null) {
      client = clientOverride;
    } else {
      final dav = validateWebDavHttpsProps(ref.read(davSettingProvider));
      client = DAVClient(dav).transport;
    }
    final currentId = ref.read(currentProfileIdProvider);
    if (currentId == null) {
      throw const MessageException('No active profile selected');
    }
    final setupAction = ref.read(setupActionProvider.notifier);
    final yamlContent = await setupAction.getProfileWithId(currentId);
    await uploadRuntimeYamlToWebDav(client, yamlContent);
  }

  Future<Profile> downloadRuntimeYamlNow({
    WebDavTransferClient? clientOverride,
  }) async {
    final WebDavTransferClient client;
    if (clientOverride != null) {
      client = clientOverride;
    } else {
      final dav = validateWebDavHttpsProps(ref.read(davSettingProvider));
      client = DAVClient(dav).transport;
    }
    final yamlContent = await downloadRuntimeYamlFromWebDav(client);
    final ownedId = await _readIntPref(runtimeYamlManagedProfilePrefKey);
    final core = ref.read(coreHandlerProvider);
    final profilesNotifier = ref.read(profilesProvider.notifier);
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final currentIdNotifier = ref.read(currentProfileIdProvider.notifier);
    final setupAction = ref.read(setupActionProvider.notifier);
    return importAndActivateRuntimeYaml(
      yamlContent: yamlContent,
      profiles: ref.read(profilesProvider),
      currentProfileId: ref.read(currentProfileIdProvider),
      ownedProfileId: ownedId,
      validateProfile: (path, key) => core.validateProfile(path, key),
      resolveProfilePath: (id) => appPath.getProfilePath(id.toString()),
      createTempFilePath: () => appPath.tempFilePath,
      putProfile: profilesNotifier.put,
      deleteProfile: profilesAction.deleteProfile,
      setCurrentProfileId: (id) => currentIdNotifier.value = id,
      applyProfile: () => setupAction.applyProfile(force: true),
      saveOwnedProfileId: (id) => ref
          .read(managedRuntimeProfileIdProvider.notifier)
          .setOwnedProfileId(id),
    );
  }

  Future<bool> runScheduledAutoBackupIfDue({
    DateTime? now,
    Future<bool> Function(DAVProps dav)? uploadOverride,
  }) async {
    final settings = ref.read(autoBackupSettingsProvider);
    if (!settings.enabled) return false;
    final dav = ref.read(davSettingProvider);
    if (dav == null) return false;
    try {
      validateWebDavHttpsProps(dav);
    } catch (_) {
      return false;
    }
    final currentTime = now ?? DateTime.now();
    final nowMs = currentTime.millisecondsSinceEpoch;
    final nextAtMs = await _readIntPref(autoBackupNextAtPrefKey) ?? 0;
    final decision = evaluateWallClockAutoBackup(
      enabled: settings.enabled,
      intervalHours: settings.hours,
      nextBackupAtMs: nextAtMs,
      nowMs: nowMs,
    );
    await _writeIntPref(autoBackupNextAtPrefKey, decision.nextDeadlineMs);
    if (!decision.shouldRunNow) {
      return false;
    }
    try {
      final uploaded = uploadOverride != null
          ? await uploadOverride(dav)
          : await ref.read(backupActionProvider.notifier).backup((
              archivePath,
            ) async {
              await DAVClient(dav).upload(archivePath);
              return true;
            });
      if (uploaded) {
        await ref
            .read(autoBackupSettingsProvider.notifier)
            .markSuccess(currentTime);
      }
      return uploaded;
    } catch (e) {
      commonPrint.log(
        'scheduled auto backup failed: $e',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }
}

final diySyncActionProvider = NotifierProvider<DiySyncActionNotifier, bool>(
  DiySyncActionNotifier.new,
);
