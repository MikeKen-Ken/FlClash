import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

import '../helpers/app_paths.dart';
import '../helpers/test_profiles.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _StubSetupAction extends SetupAction {
  int applyCount = 0;
  bool nextResult = true;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    applyCount++;
    return nextResult;
  }
}

class _StubDiyProfilesAction extends DiyProfilesActionNotifier {
  int mergeCount = 0;

  @override
  Future<MergeProfileResult> mergeSelectedProfiles({
    bool triggerUpload = true,
    Map<int, bool>? inclusionOverride,
  }) async {
    mergeCount++;
    return const MergeProfileResult(
      yaml: '',
      proxyCount: 1,
      droppedCount: 0,
      sourceCount: 1,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Script-first config fidelity (Gate 1 & Gate 2)', () {
    test(
      'preserves every post-script YAML field verbatim for non-custom profiles',
      () async {
        final rawConfig = <String, dynamic>{
          'mixed-port': 7890,
          'allow-lan': false,
          'ipv6': true,
          'mode': 'rule',
          'log-level': 'debug',
          'find-process-mode': 'always',
          'tcp-concurrent': true,
          'unified-delay': false,
          'keep-alive-interval': 15,
          'keep-alive-idle': 15,
          'disable-keep-alive': false,
          'interface-name': 'en0',
          'routing-mark': 666,
          'geo-auto-update': false,
          'geo-update-interval': 72,
          'geox-url': {'mmdb': 'https://custom.test/country.mmdb'},
          'global-ua': 'CustomScriptUA/1.0',
          'external-controller': '127.0.0.1:9090',
          'secret': 'my-script-secret',
          'profile': {'store-selected': false, 'store-fake-ip': true},
          'dns': {
            'enable': true,
            'enhanced-mode': 'fake-ip',
            'nameserver': ['https://1.1.1.1/dns-query'],
          },
          'tun': {
            'enable': true,
            'stack': 'mixed',
            'device': 'vEthernet',
            'mtu': 1500,
            'strict-route': true,
            'dns-hijack': ['any:53', 'tcp://any:53'],
            'route-exclude-address': ['192.168.0.0/16'],
          },
          'sniffer': {'enable': true, 'force-dns-mapping': true},
          'rules': ['IP-CIDR,1.2.3.4/32,DIRECT,no-resolve', 'MATCH,Final'],
        };

        final result = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/profiles',
            profileId: 42,
            profileType: ProfileType.file,
            rawConfig: rawConfig,
            realPatchConfig: const PatchClashConfig(
              mixedPort: 17890,
              allowLan: true,
              mode: Mode.global,
              logLevel: LogLevel.error,
              findProcessMode: FindProcessMode.strict,
              interfaceNameMode: InterfaceNameMode.clear,
              routingMark: 0,
              geoAutoUpdate: true,
              geoUpdateInterval: 24,
              globalUa: 'AppUA/9.9',
              tun: Tun(
                enable: true,
                device: 'PrismGate',
                stack: TunStack.gvisor,
              ),
              hosts: {'ignored.local': '1.2.3.4'},
            ),
            appendSystemDns: true,
            bypassPrivateRoute: true,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [
              Rule(
                ruleAction: RuleAction.DOMAIN,
                content: 'x.test',
                ruleTarget: 'DIRECT',
              ),
            ],
            defaultUA: 'AppDefaultUA',
          ),
        );

        final doc = loadYaml(result.yaml) as YamlMap;
        expect(doc['mixed-port'], 7890);
        expect(doc['allow-lan'], isFalse);
        expect(doc['ipv6'], isTrue);
        expect(doc['mode'], 'rule');
        expect(doc['log-level'], 'debug');
        expect(doc['find-process-mode'], 'always');
        expect(doc['keep-alive-interval'], 15);
        expect(doc['interface-name'], 'en0');
        expect(doc['routing-mark'], 666);
        expect(doc['geo-auto-update'], isFalse);
        expect(doc['geo-update-interval'], 72);
        expect(doc['geox-url']['mmdb'], 'https://custom.test/country.mmdb');
        expect(doc['global-ua'], 'CustomScriptUA/1.0');
        expect(doc['external-controller'], '127.0.0.1:9090');
        expect(doc['secret'], 'my-script-secret');
        expect(doc.containsKey('mitm'), isFalse);
        expect(doc.containsKey('hosts'), isFalse);
        expect(doc['dns']['nameserver'], ['https://1.1.1.1/dns-query']);
        final tun = doc['tun'] as YamlMap;
        expect(tun['enable'], isTrue);
        expect(tun['device'], 'vEthernet');
        expect(tun['stack'], 'mixed');
        expect(tun['mtu'], 1500);
        expect(tun['strict-route'], isTrue);
        expect(tun['dns-hijack'], ['any:53', 'tcp://any:53']);
        expect(tun['route-exclude-address'], ['192.168.0.0/16']);
        expect(doc['rules'], [
          'IP-CIDR,1.2.3.4/32,DIRECT,no-resolve',
          'MATCH,Final',
        ]);
      },
    );

    test(
      'applies explicit LAN overrides & strict-route mutex only when requested',
      () async {
        final rawConfig = <String, dynamic>{
          'mixed-port': 7890,
          'allow-lan': false,
          'tun': {'enable': true, 'strict-route': true, 'device': 'vEthernet'},
        };

        final result = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/profiles',
            profileId: 43,
            profileType: ProfileType.file,
            rawConfig: rawConfig,
            realPatchConfig: const PatchClashConfig(),
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'AppDefaultUA',
            mixedPortOverride: 23456,
            allowLanOverride: true,
            disableStrictRouteForLan: true,
          ),
        );

        final doc = loadYaml(result.yaml) as YamlMap;
        expect(doc['mixed-port'], 23456);
        expect(doc['allow-lan'], isTrue);
        expect(doc['tun']['device'], 'vEthernet');
        expect(doc['tun']['strict-route'], isFalse);
      },
    );

    test('toUpdateParams sends only tun.enable and explicit LAN overrides', () {
      const cfg = PatchClashConfig(
        mixedPort: 19999,
        allowLan: true,
        findProcessMode: FindProcessMode.strict,
        mode: Mode.global,
        logLevel: LogLevel.error,
        tun: Tun(enable: true, device: 'PrismGate', stack: TunStack.gvisor),
      );
      final params = cfg.toUpdateParams(
        options: const CoreOptions(testUrl: ''),
      );
      final json = jsonDecode(jsonEncode(params)) as Map<String, Object?>;

      expect(json['tun'], {'enable': true});
      expect(json.containsKey('mixed-port'), isFalse);
      expect(json.containsKey('allow-lan'), isFalse);
      expect(json.containsKey('find-process-mode'), isFalse);
      expect(json.containsKey('mode'), isFalse);
      expect(json.containsKey('log-level'), isFalse);
      expect(json['geox-url'], isEmpty);

      final withLan = cfg.toUpdateParams(
        options: const CoreOptions(testUrl: ''),
        mixedPortOverride: 24567,
        allowLanOverride: true,
      );
      final withLanJson =
          jsonDecode(jsonEncode(withLan)) as Map<String, Object?>;
      expect(withLanJson['mixed-port'], 24567);
      expect(withLanJson['allow-lan'], isTrue);
    });
  });

  group('Global script resolution & DIY gaps', () {
    test(
      'resolveEffectiveScriptId prefers profile scriptId, falls back to global, and skips managed runtime YAML',
      () {
        final normal = Profile.normal(label: 'Local');
        final withOwn = normal.copyWith(scriptId: 101);
        final custom = Profile.custom(label: 'Custom');
        final consumer = Profile.normal(label: 'clash-runtime.yaml');

        expect(
          resolveEffectiveScriptId(
            profile: normal,
            globalScriptId: 202,
            managedRuntimeProfileId: consumer.id,
          ),
          202,
        );
        expect(
          resolveEffectiveScriptId(
            profile: withOwn,
            globalScriptId: 202,
            managedRuntimeProfileId: consumer.id,
          ),
          101,
        );
        expect(
          resolveEffectiveScriptId(
            profile: custom,
            globalScriptId: 202,
            managedRuntimeProfileId: consumer.id,
          ),
          isNull,
        );
        expect(
          resolveEffectiveScriptId(
            profile: consumer,
            globalScriptId: 202,
            managedRuntimeProfileId: consumer.id,
          ),
          isNull,
        );
      },
    );

    test(
      'buildSessionRulesOverlayYaml keeps mode=rule and rewrites Direct/Global/Offline rules',
      () {
        const baseYaml = '''
mode: rule
dns:
  enable: true
  nameserver-policy:
    geosite:cn: 223.5.5.5
proxy-groups:
  - name: Auto
    type: fallback
  - name: Direct
    type: select
rules:
  - DOMAIN,example.com,Auto
  - MATCH,Final
''';

        final directDoc =
            loadYaml(
                  buildSessionRulesOverlayYaml(
                    baseRuntimeYaml: baseYaml,
                    rules: const [],
                    offlineMode: false,
                    outboundMode: Mode.direct,
                  ),
                )
                as YamlMap;
        expect(directDoc['mode'], 'rule');
        expect(directDoc['rules'], ['MATCH,Direct']);
        expect(
          (directDoc['dns'] as YamlMap).containsKey('nameserver-policy'),
          isFalse,
        );

        final globalDoc =
            loadYaml(
                  buildSessionRulesOverlayYaml(
                    baseRuntimeYaml: baseYaml,
                    rules: const [],
                    offlineMode: false,
                    outboundMode: Mode.global,
                  ),
                )
                as YamlMap;
        expect(globalDoc['mode'], 'rule');
        expect(globalDoc['rules'], ['MATCH,Auto']);
        expect(
          (globalDoc['dns'] as YamlMap).containsKey('nameserver-policy'),
          isFalse,
        );

        final offlineDoc =
            loadYaml(
                  buildSessionRulesOverlayYaml(
                    baseRuntimeYaml: baseYaml,
                    rules: const [],
                    offlineMode: true,
                    outboundMode: Mode.rule,
                  ),
                )
                as YamlMap;
        expect(offlineDoc['mode'], 'rule');
        expect(offlineDoc['rules'], ['MATCH,REJECT']);
      },
    );

    test(
      'computeHideTimeout filters nodes exceeding maxDelayMs while keeping selected & group entries',
      () {
        const group = Group(
          name: 'Auto',
          type: GroupType.URLTest,
          all: [
            Proxy(name: 'Fast', type: 'ss'),
            Proxy(name: 'Slow', type: 'ss'),
            Proxy(name: 'SelectedSlow', type: 'ss'),
            Proxy(name: 'Timeout', type: 'ss'),
            Proxy(name: 'DIRECT', type: 'Direct'),
          ],
          testUrl: 'https://test.example/204',
        );

        final filtered = computeHideTimeout(
          groups: const [group],
          allGroups: const [group],
          delayMap: const {
            'https://test.example/204': {
              'Fast': 120,
              'Slow': 650,
              'SelectedSlow': 900,
              'Timeout': -1,
            },
          },
          selectedMap: const {'Auto': 'SelectedSlow'},
          defaultTestUrl: 'https://test.example/204',
          hideTimeout: false,
          maxDelayMs: 500,
        );

        expect(filtered.single.all.map((e) => e.name).toList(), [
          'Fast',
          'SelectedSlow',
          'DIRECT',
        ]);
      },
    );

    test(
      'evaluateWallClockAutoBackup schedules and fires on due wall-clock slot',
      () {
        const hourMs = 3600 * 1000;
        const now = 1_700_000_000_000;

        final first = evaluateWallClockAutoBackup(
          enabled: true,
          intervalHours: 24,
          nextBackupAtMs: 0,
          nowMs: now,
        );
        expect(first.shouldRunNow, isFalse);
        expect(first.nextDeadlineMs, now + 24 * hourMs);

        final beforeDue = evaluateWallClockAutoBackup(
          enabled: true,
          intervalHours: 24,
          nextBackupAtMs: first.nextDeadlineMs,
          nowMs: now + 23 * hourMs,
        );
        expect(beforeDue.shouldRunNow, isFalse);
        expect(beforeDue.nextDeadlineMs, first.nextDeadlineMs);

        final atDue = evaluateWallClockAutoBackup(
          enabled: true,
          intervalHours: 24,
          nextBackupAtMs: first.nextDeadlineMs,
          nowMs: now + 25 * hourMs,
        );
        expect(atDue.shouldRunNow, isTrue);
        expect(atDue.nextDeadlineMs, now + 49 * hourMs);
      },
    );

    test(
      'DiyProfileActivationNotifier tracks states and retries activation without download',
      () async {
        SharedPreferences.setMockInitialValues({});
        final tempDir = await Directory.systemTemp.createTemp(
          'activation_test',
        );
        addTearDown(() => tempDir.delete(recursive: true));
        await useAppPaths(tempDir);

        final profile = Profile.normal(label: 'Local');
        final profilePath = p.join(
          tempDir.path,
          'profiles',
          '${profile.id}.yaml',
        );
        await File(profilePath).create(recursive: true);
        await File(profilePath).writeAsString('proxies: []\n');

        final mockCore = _MockCoreHandlerInterface();
        when(
          () => mockCore.validateConfig(any()),
        ).thenAnswer((_) async => null);
        final stubSetup = _StubSetupAction();
        final stubDiyProfiles = _StubDiyProfilesAction();
        final container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            coreHandlerProvider.overrideWithValue(
              CoreController.scoped(mockCore),
            ),
            setupActionProvider.overrideWith(() => stubSetup),
            diyProfilesActionProvider.overrideWith(() => stubDiyProfiles),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(diyProfileActivationProvider.notifier);
        await notifier.markDownloadFailed(profile.id, 'timeout');
        expect(
          container.read(diyProfileActivationProvider)[profile.id]?.phase,
          ProfileActivationPhase.downloadFailed,
        );

        await notifier.markDownloadedPending(profile.id);
        expect(
          container
              .read(diyProfileActivationProvider)[profile.id]
              ?.canRetryActivate,
          isTrue,
        );

        final retried = await notifier.retryActivateWithoutDownload(profile.id);
        expect(retried, isTrue);
        expect(stubSetup.applyCount, 1);
        final activated = container.read(
          diyProfileActivationProvider,
        )[profile.id];
        expect(activated?.phase, ProfileActivationPhase.activated);
        expect(activated?.lastActivatedAtMs, isNotNull);
        expect(activated?.statusLabel(), startsWith('Activated '));
      },
    );
  });
}
