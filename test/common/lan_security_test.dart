import 'dart:math' as math;

import 'package:fl_clash/common/lan_security.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('picks safe random mixed ports outside disallowed range', () async {
    final rng = math.Random(42);
    for (var i = 0; i < 30; i++) {
      final port = pickRandomSafeMixedPort(currentPort: 12345, random: rng);
      expect(port, greaterThanOrEqualTo(lanSafePortMin));
      expect(port, lessThanOrEqualTo(lanSafePortMax));
      expect(lanDisallowedPorts.contains(port), isFalse);
      expect(port, isNot(12345));
    }
    final available = await findAvailableSafeMixedPort(currentPort: 7890);
    expect(available, greaterThanOrEqualTo(lanSafePortMin));
    expect(lanDisallowedPorts.contains(available), isFalse);
  });

  test('disables strict-route when Allow LAN is enabled', () {
    const initial = PatchClashConfig(
      allowLan: false,
      tunOverride: ProfileTun(strictRoute: true),
    );
    final updated = applyAllowLanWithStrictRouteMutex(initial, true);
    expect(updated.allowLan, isTrue);
    expect(updated.tunOverride.strictRoute, isFalse);

    final disabled = applyAllowLanWithStrictRouteMutex(initial, false);
    expect(disabled.allowLan, isFalse);
    expect(disabled.tunOverride.strictRoute, isTrue);
  });

  test('filters remote LAN device IPs and injects LAN policy YAML', () {
    final now = DateTime.utc(2026, 11, 29);
    final rows = [
      TrackerInfo(
        id: '1',
        upload: 0,
        download: 0,
        start: now,
        metadata: const Metadata(sourceIP: '127.0.0.1'),
        chains: const [],
        rule: '',
        rulePayload: '',
      ),
      TrackerInfo(
        id: '2',
        upload: 0,
        download: 0,
        start: now,
        metadata: const Metadata(sourceIP: '192.168.1.2', process: 'chrome'),
        chains: const [],
        rule: '',
        rulePayload: '',
      ),
      TrackerInfo(
        id: '3',
        upload: 0,
        download: 0,
        start: now,
        metadata: const Metadata(sourceIP: '192.168.1.10'),
        chains: const [],
        rule: '',
        rulePayload: '',
      ),
      TrackerInfo(
        id: '4',
        upload: 0,
        download: 0,
        start: now,
        metadata: const Metadata(sourceIP: '192.168.1.50'),
        chains: const [],
        rule: '',
        rulePayload: '',
      ),
    ];

    final ips = extractRemoteLanDeviceIps(rows, {'192.168.1.10'});
    expect(ips, ['192.168.1.50']);

    const policy = LanDevicePolicy(
      maxDevices: 3,
      overLimitAction: 'reject',
      blockedDevices: ['192.168.1.50'],
    );
    final mergedYaml = injectLanPolicyIntoYaml('mode: rule\n', policy);
    final parsed = loadPlainYaml(mergedYaml) as Map<String, Object?>;
    final cfa = parsed['clash-for-android'] as Map<String, Object?>;
    expect(cfa['lan-max-devices'], 3);
    expect(cfa['lan-over-limit-action'], 'reject');
    expect(cfa['lan-blocked-devices'], ['192.168.1.50']);
  });
}
