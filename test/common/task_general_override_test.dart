import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _profile = <String, dynamic>{
  'unified-delay': false,
  'tcp-concurrent': false,
  'ipv6': true,
  'geodata-loader': 'standard',
};

Future<YamlMap> _configOf(
  PatchClashConfig patchConfig, {
  Map<String, dynamic> rawConfig = _profile,
  ProfileType profileType = ProfileType.custom,
}) async {
  final result = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 1,
      profileType: profileType,
      rawConfig: rawConfig,
      realPatchConfig: patchConfig,
      overrides: const ProfileOverrides(),
      appendSystemDns: false,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'FlClash-Test',
    ),
  );
  return loadYaml(result.yaml) as YamlMap;
}

void main() {
  test('leaves the profile alone without picked keys', () async {
    final config = await _configOf(const PatchClashConfig());

    for (final MapEntry(:key, :value) in _profile.entries) {
      expect(config[key], value, reason: key);
    }
  });

  test('preserves profile keys and fills only omitted picked keys', () async {
    final preserved = await _configOf(
      const PatchClashConfig(
        tcpConcurrent: true,
        geodataLoader: GeodataLoader.memconservative,
        generalOverrideKeys: {
          GeneralOverrideKey.tcpConcurrent,
          GeneralOverrideKey.geodataLoader,
        },
      ),
    );

    expect(preserved['tcp-concurrent'], false);
    expect(preserved['geodata-loader'], 'standard');
    expect(preserved['unified-delay'], false);
    expect(preserved['ipv6'], true);

    final filled = await _configOf(
      const PatchClashConfig(
        tcpConcurrent: true,
        generalOverrideKeys: {GeneralOverrideKey.tcpConcurrent},
      ),
      rawConfig: const {'unified-delay': false},
    );

    expect(filled['tcp-concurrent'], true);
    expect(filled['unified-delay'], false);
  });

  test('keeps the test URL out of the profile', () async {
    final config = await _configOf(
      const PatchClashConfig(
        testUrl: 'https://probe.test/204',
        generalOverrideKeys: {GeneralOverrideKey.testUrl},
      ),
    );

    expect(config.containsKey('test-url'), isFalse);
  });
}
