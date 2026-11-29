import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _overrides = ProfileOverrides(
  tun: ProfileTun(
    mtu: 1400,
    disableIcmpForwarding: true,
    excludeInterface: ['docker0'],
  ),
  tunOverrideKeys: {
    TunOverrideKey.mtu,
    TunOverrideKey.disableIcmpForwarding,
    TunOverrideKey.excludeInterface,
  },
);

Future<YamlMap> _tunOf({
  required Map<String, dynamic> rawConfig,
  ProfileOverrides overrides = _overrides,
  bool bypassPrivateRoute = false,
  String? defaultTunDnsMode,
  ProfileType profileType = ProfileType.custom,
}) async {
  final result = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 1,
      profileType: profileType,
      rawConfig: rawConfig,
      realPatchConfig: const PatchClashConfig(),
      overrides: overrides,
      bypassPrivateRoute: bypassPrivateRoute,
      appendSystemDns: false,
      defaultTunDnsMode: defaultTunDnsMode,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'FlClash-Test',
    ),
  );
  final config = loadYaml(result.yaml) as YamlMap;
  return config['tun'] as YamlMap;
}

void main() {
  test('fills the default DNS mode only where the profile leaves it', () async {
    final filled = await _tunOf(rawConfig: {}, defaultTunDnsMode: 'native');
    final blank = await _tunOf(
      rawConfig: {
        'tun': {'dns-mode': ''},
      },
      defaultTunDnsMode: 'native',
    );
    final picked = await _tunOf(
      rawConfig: {
        'tun': {'dns-mode': 'disabled'},
      },
      defaultTunDnsMode: 'native',
    );
    final untouched = await _tunOf(rawConfig: {});

    expect(filled['dns-mode'], 'native');
    expect(blank['dns-mode'], 'native');
    expect(picked['dns-mode'], 'disabled');
    expect(untouched.containsKey('dns-mode'), isFalse);
  });

  test('writes the selected keys beside the network settings', () async {
    final tun = await _tunOf(rawConfig: {});

    expect(tun['disable-icmp-forwarding'], true);
    expect(tun['exclude-interface'], ['docker0']);
    expect(tun['mtu'], 1400);
  });

  test('replaces the same keys of the profile and keeps the rest', () async {
    final tun = await _tunOf(
      rawConfig: {
        'tun': {
          'exclude-interface': ['eth1'],
          'include-uid': [1000],
        },
      },
    );

    expect(tun['exclude-interface'], ['docker0']);
    expect(tun['include-uid'], [1000]);
  });

  test('preserves the profile dns-hijack unless a key is picked', () async {
    const profileHijack = {
      'tun': {
        'dns-hijack': ['198.18.0.2:53'],
      },
    };
    final fallback = await _tunOf(
      rawConfig: {},
      overrides: const ProfileOverrides(),
    );
    final tun = await _tunOf(
      rawConfig: profileHijack,
      overrides: const ProfileOverrides(),
    );
    final picked = await _tunOf(
      rawConfig: profileHijack,
      overrides: const ProfileOverrides(
        tun: ProfileTun(dnsHijack: ['tcp://any:53']),
        tunOverrideKeys: {TunOverrideKey.dnsHijack},
      ),
    );

    expect(fallback['dns-hijack'], defaultDnsHijack);
    expect(tun['dns-hijack'], ['198.18.0.2:53']);
    expect(picked['dns-hijack'], ['tcp://any:53']);
  });

  test('preserves profile tun and engine fields with default TUN on', () async {
    final res = await makeRealProfileTask(
      const MakeRealProfileState(
        profilesPath: '/profiles',
        profileId: 1,
        rawConfig: {
          'keep-alive-interval': 15,
          'find-process-mode': 'always',
          'tun': {
            'stack': 'mixed',
            'device': 'vEthernet',
            'mtu': 1500,
            'strict-route': true,
            'endpoint-independent-nat': true,
          },
        },
        realPatchConfig: PatchClashConfig(),
        bypassPrivateRoute: false,
        appendSystemDns: false,
        proxyGroups: [],
        rules: [],
        addedRules: [],
        defaultUA: 'PrismGate-Test',
      ),
    );
    final doc = loadYaml(res.yaml) as YamlMap;
    expect(doc['keep-alive-interval'], 15);
    expect(doc['find-process-mode'], 'always');
    final tun = doc['tun'] as YamlMap;
    expect(tun['enable'], isTrue);
    expect(tun['stack'], 'mixed');
    expect(tun['device'], 'vEthernet');
    expect(tun['mtu'], 1500);
    expect(tun['strict-route'], isTrue);
    expect(tun['endpoint-independent-nat'], isTrue);
  });

  test(
    'excludes private ranges after the routes the profile excludes',
    () async {
      final tun = await _tunOf(
        rawConfig: {
          'tun': {
            'route-exclude-address': ['100.64.0.0/10'],
          },
        },
        overrides: const ProfileOverrides(),
        bypassPrivateRoute: true,
      );

      expect(tun['route-exclude-address'], [
        '100.64.0.0/10',
        ...privateRouteAddress,
      ]);
    },
  );

  test('leaves the profile alone without picked keys', () async {
    final tun = await _tunOf(
      rawConfig: {
        'tun': {
          'mtu': 1500,
          'exclude-interface': ['eth1'],
        },
      },
      overrides: const ProfileOverrides(
        tun: ProfileTun(disableIcmpForwarding: true),
      ),
    );

    expect(tun['mtu'], 1500);
    expect(tun['exclude-interface'], ['eth1']);
    expect(tun.containsKey('disable-icmp-forwarding'), isFalse);
  });
}
