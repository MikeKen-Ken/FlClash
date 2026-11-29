import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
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
