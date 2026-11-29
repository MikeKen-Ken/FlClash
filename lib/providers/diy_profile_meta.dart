import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DiyProfileMetaNotifier extends Notifier<Map<int, DiyProfileMeta>> {
  var _mutated = false;

  @override
  Map<int, DiyProfileMeta> build() {
    _mutated = false;
    unawaited(_restore());
    return const {};
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(diyProfileMetaPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final parsed = <int, DiyProfileMeta>{};
      for (final entry in decoded.entries) {
        final id = int.tryParse(entry.key.toString());
        if (id == null || entry.value is! Map) continue;
        final meta = DiyProfileMeta.fromJson(
          Map<String, Object?>.from(entry.value as Map),
        );
        if (!meta.isEmpty) {
          parsed[id] = meta;
        }
      }
      state = parsed;
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(Map<int, DiyProfileMeta> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = <String, Object?>{
        for (final entry in next.entries)
          if (!entry.value.isEmpty) entry.key.toString(): entry.value.toJson(),
      };
      if (encoded.isEmpty) {
        await prefs.remove(diyProfileMetaPrefKey);
      } else {
        await prefs.setString(diyProfileMetaPrefKey, json.encode(encoded));
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  DiyProfileMeta metaFor(int profileId) =>
      state[profileId] ?? const DiyProfileMeta();

  Future<void> setMeta(int profileId, DiyProfileMeta meta) async {
    _mutated = true;
    final next = Map<int, DiyProfileMeta>.from(state);
    if (meta.isEmpty) {
      next.remove(profileId);
    } else {
      next[profileId] = meta;
    }
    state = next;
    await _persist(next);
  }

  Future<void> setHomeUrlIfEmpty(int profileId, String rawHomeUrl) async {
    final normalized = normalizeSubscriptionHomeUrl(rawHomeUrl);
    if (normalized == null) return;
    final current = metaFor(profileId);
    if (current.homeUrl.trim().isNotEmpty) return;
    await setMeta(profileId, current.copyWith(homeUrl: normalized));
  }

  Future<void> remove(int profileId) async {
    if (!state.containsKey(profileId)) return;
    _mutated = true;
    final next = Map<int, DiyProfileMeta>.from(state)..remove(profileId);
    state = next;
    await _persist(next);
  }
}

final diyProfileMetaProvider =
    NotifierProvider<DiyProfileMetaNotifier, Map<int, DiyProfileMeta>>(
      DiyProfileMetaNotifier.new,
    );

class DiyProfileActivationNotifier
    extends Notifier<Map<int, ProfileActivationRecord>> {
  var _mutated = false;

  @override
  Map<int, ProfileActivationRecord> build() {
    _mutated = false;
    unawaited(_restore());
    return const {};
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _mutated) return;
      final raw = prefs.getString(diyProfileActivationPrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final parsed = <int, ProfileActivationRecord>{};
      for (final entry in decoded.entries) {
        final id = int.tryParse(entry.key.toString());
        if (id == null || entry.value is! Map) continue;
        final record = ProfileActivationRecord.fromJson(
          Map<String, Object?>.from(entry.value as Map),
        );
        if (!record.isEmpty) {
          parsed[id] = record;
        }
      }
      state = parsed;
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _persist(Map<int, ProfileActivationRecord> next) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = <String, Object?>{
        for (final entry in next.entries)
          if (!entry.value.isEmpty) entry.key.toString(): entry.value.toJson(),
      };
      if (encoded.isEmpty) {
        await prefs.remove(diyProfileActivationPrefKey);
      } else {
        await prefs.setString(
          diyProfileActivationPrefKey,
          json.encode(encoded),
        );
      }
    } catch (_) {
      // Ignored in tests without platform SharedPreferences bindings.
    }
  }

  Future<void> _setRecord(int profileId, ProfileActivationRecord record) async {
    _mutated = true;
    final next = Map<int, ProfileActivationRecord>.from(state);
    if (record.isEmpty) {
      next.remove(profileId);
    } else {
      next[profileId] = record;
    }
    state = next;
    await _persist(next);
  }

  Future<void> markDownloadFailed(int profileId, Object error) {
    final prev = state[profileId];
    return _setRecord(
      profileId,
      ProfileActivationRecord(
        phase: ProfileActivationPhase.downloadFailed,
        lastActivatedAtMs: prev?.lastActivatedAtMs,
        lastError: compactError(error),
      ),
    );
  }

  Future<void> markDownloadedPending(int profileId) {
    final prev = state[profileId];
    return _setRecord(
      profileId,
      ProfileActivationRecord(
        phase: ProfileActivationPhase.downloadedPendingActivation,
        lastActivatedAtMs: prev?.lastActivatedAtMs,
      ),
    );
  }

  Future<void> markActivated(int profileId, {DateTime? now}) {
    final at = now ?? DateTime.now();
    return _setRecord(
      profileId,
      ProfileActivationRecord(
        phase: ProfileActivationPhase.activated,
        lastActivatedAtMs: at.millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> markActivationFailed(int profileId, Object error) {
    final prev = state[profileId];
    return _setRecord(
      profileId,
      ProfileActivationRecord(
        phase: ProfileActivationPhase.activationFailed,
        lastActivatedAtMs: prev?.lastActivatedAtMs,
        lastError: compactError(error),
      ),
    );
  }

  Future<void> remove(int profileId) async {
    if (!state.containsKey(profileId)) return;
    _mutated = true;
    final next = Map<int, ProfileActivationRecord>.from(state)
      ..remove(profileId);
    state = next;
    await _persist(next);
  }

  /// Retries validation and activation directly from the cached local file
  /// without re-downloading over the network.
  Future<bool> retryActivateWithoutDownload(int profileId) async {
    final profiles = ref.read(profilesProvider);
    final profile = profiles.getProfile(profileId);
    if (profile == null) {
      throw const MessageException('Profile not found');
    }
    final cachedPath = await appPath.getProfilePath(profileId.toString());
    if (!await File(cachedPath).exists()) {
      throw const MessageException(
        'Cached profile file not found; please sync first',
      );
    }
    try {
      final issue = await ref
          .read(coreHandlerProvider)
          .validateProfile(cachedPath, profile.ageSecretKey);
      if (issue != null) {
        throw MessageException(issue);
      }
      final mergeTarget = findMergeTargetProfile(profiles);
      if (mergeTarget != null && profile.type == ProfileType.url) {
        await ref
            .read(diyProfilesActionProvider.notifier)
            .mergeSelectedProfiles();
        await markActivated(profileId);
        return true;
      }
      if (ref.read(currentProfileIdProvider) != profileId) {
        ref.read(currentProfileIdProvider.notifier).value = profileId;
      }
      final ok = await ref
          .read(setupActionProvider.notifier)
          .applyProfile(force: true);
      if (!ok) {
        throw const MessageException('Failed to activate profile');
      }
      await markActivated(profileId);
      return true;
    } catch (error) {
      await markActivationFailed(profileId, error);
      rethrow;
    }
  }
}

final diyProfileActivationProvider =
    NotifierProvider<
      DiyProfileActivationNotifier,
      Map<int, ProfileActivationRecord>
    >(DiyProfileActivationNotifier.new);
