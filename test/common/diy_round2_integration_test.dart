import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/common/connectivity_sync.dart';
import 'package:fl_clash/common/connectivity_sync_protocol.dart';
import 'package:fl_clash/common/lan_security.dart';
import 'package:fl_clash/common/profile_merge.dart';
import 'package:fl_clash/common/runtime_lan_share.dart';
import 'package:fl_clash/common/runtime_yaml_sync.dart';
import 'package:fl_clash/common/session_rules.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/diy_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _LoopbackWebDavServer {
  _LoopbackWebDavServer._(this._server);

  final HttpServer _server;
  final Map<String, Uint8List> files = {};
  final List<({String method, String path})> requests = [];

  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server.port}');

  static Future<_LoopbackWebDavServer> start() async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final wrapper = _LoopbackWebDavServer._(http);
    http.listen(wrapper._handle);
    return wrapper;
  }

  Future<void> _handle(HttpRequest req) async {
    final relPath = req.uri.path.replaceFirst(RegExp(r'^/+'), '');
    requests.add((method: req.method, path: req.uri.path));
    switch (req.method) {
      case 'MKCOL':
        req.response.statusCode = HttpStatus.created;
      case 'PUT':
        final builder = BytesBuilder(copy: false);
        await for (final chunk in req) {
          builder.add(chunk);
        }
        files[relPath] = builder.takeBytes();
        req.response.statusCode = HttpStatus.created;
      case 'GET':
        final clean = relPath.replaceAll(RegExp(r'/+$'), '');
        final data = files[clean];
        if (data == null) {
          req.response.statusCode = HttpStatus.notFound;
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(data);
        }
      case 'PROPFIND':
        final cleanPrefix = relPath.endsWith('/') ? relPath : '$relPath/';
        final xml = StringBuffer('<D:multistatus xmlns:D="DAV:">');
        for (final key in files.keys) {
          if (key.startsWith(cleanPrefix)) {
            xml.write('<D:response><D:href>/$key</D:href></D:response>');
          }
        }
        xml.write('</D:multistatus>');
        req.response.statusCode = 207;
        req.response.headers.contentType = ContentType('application', 'xml');
        req.response.write(xml.toString());
      default:
        req.response.statusCode = HttpStatus.methodNotAllowed;
    }
    await req.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

void main() {
  late HttpOverrides? savedOverrides;
  late _LoopbackWebDavServer server;
  late Directory tempDir;

  setUp(() async {
    savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    server = await _LoopbackWebDavServer.start();
    tempDir = Directory.systemTemp.createTempSync('diy_r2_');
  });

  tearDown(() async {
    HttpOverrides.global = savedOverrides;
    await server.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  DAVTransport buildTransport() {
    return DAVTransport(
      uri: server.baseUri.toString(),
      user: 'alice',
      password: 'secret',
    );
  }

  test('uploads and downloads runtime YAML with legacy 404 fallback', () async {
    final transport = buildTransport();
    const yamlText = 'mode: rule\nproxies: []\n';

    await uploadRuntimeYamlToWebDav(transport, yamlText);
    expect(utf8.decode(server.files[runtimeYamlPrimaryPath]!), yamlText);
    expect(await downloadRuntimeYamlFromWebDav(transport), yamlText);

    server.files.remove(runtimeYamlPrimaryPath);
    const legacyText = 'mode: global\nproxies: []\n';
    server.files[runtimeYamlLegacyPath] = Uint8List.fromList(
      utf8.encode(legacyText),
    );
    expect(await downloadRuntimeYamlFromWebDav(transport), legacyText);
  });

  test(
    'syncs connectivity stats over HTTP WebDAV and honors resets',
    () async {
      final now = DateTime.utc(2026, 11, 29, 8);
      const dayKey = '2026-11-29';
      final remoteSnap = DeviceSnapshot(
        v: connectivitySyncProtocolVersion,
        deviceId: 'remote_phone',
        revision: 1,
        slot: 1,
        updatedAt: now.millisecondsSinceEpoch,
        resets: const {},
        generations: const {},
        data: const {
          'JP-01': ProxyConnectivityEntry(
            days: {dayKey: DayConnectivityCounts(success: 4, failure: 0)},
          ),
        },
        clearAll: ClearAllWatermark.zero,
        deviceName: 'Android Pixel',
      );
      final snapFile = snapshotFileName('remote_phone', 1);
      final remotePath = '$connectivitySyncRemoteDevicesDir/$snapFile';
    server.files[remotePath] = Uint8List.fromList(
      utf8.encode(json.encode(remoteSnap.toJson())),
    );

    final statsFile = File(p.join(tempDir.path, connectivityStatsFileName));
    const localStats = ConnectivityStatsFile(
      version: connectivityStatsStoreVersion,
      data: {
        'HK-01': ProxyConnectivityEntry(
          days: {dayKey: DayConnectivityCounts(success: 2, failure: 1)},
        ),
      },
    );
    await statsFile.writeAsString(json.encode(localStats.toJson()));

    final transport = buildTransport();
    final res = await syncConnectivityStats(
      client: transport,
      homeDir: tempDir.path,
      deviceName: 'Windows PC',
      now: now,
    );
    expect(res.proxyCount, 2);
    expect(res.pulled.single.device, 'Android Pixel');

    final merged = await loadConnectivityStats(tempDir.path);
    expect(merged.data['HK-01']?.days[dayKey]?.success, 2);
    expect(merged.data['JP-01']?.days[dayKey]?.success, 4);

    await resetConnectivityStats(tempDir.path, proxyName: 'JP-01', now: now);
    final resAfterReset = await syncConnectivityStats(
      client: transport,
      homeDir: tempDir.path,
      deviceName: 'Windows PC',
      now: now.add(const Duration(minutes: 1)),
    );
    expect(resAfterReset.proxyCount, 1);
  });

  test('activates runtime YAML and rolls back cleanly on failure', () async {
    final profilesDir = Directory(p.join(tempDir.path, 'profiles'))
      ..createSync();
    final stored = <int, Profile>{
      1: Profile.normal(id: 1, label: 'Main'),
    };
    final mainFile = File(p.join(profilesDir.path, '1.yaml'));
    await mainFile.writeAsString('mode: rule\n');
    int? currentId = 1;
    int? ownedId;

    Future<String> pathFor(int id) async {
      return p.join(profilesDir.path, '$id.yaml');
    }

    final activated = await importAndActivateRuntimeYaml(
      yamlContent: 'mode: direct\n',
      profiles: stored.values.toList(),
      currentProfileId: currentId,
      ownedProfileId: ownedId,
      validateProfile: (_, _) async => null,
      resolveProfilePath: pathFor,
      createTempFilePath: () async => p.join(tempDir.path, 'tmp.yaml'),
      putProfile: (p0) => stored[p0.id] = p0,
      deleteProfile: (id) async {
        stored.remove(id);
        final file = File(p.join(profilesDir.path, '$id.yaml'));
        if (file.existsSync()) file.deleteSync();
      },
      setCurrentProfileId: (id) => currentId = id,
      applyProfile: () async => true,
      saveOwnedProfileId: (id) async => ownedId = id,
    );
    expect(ownedId, activated.id);
    expect(currentId, activated.id);
    final activatedPath = await pathFor(activated.id);
    expect(File(activatedPath).readAsStringSync(), 'mode: direct\n');

    await expectLater(
      importAndActivateRuntimeYaml(
        yamlContent: 'mode: global\n',
        profiles: stored.values.toList(),
        currentProfileId: currentId,
        ownedProfileId: ownedId,
        validateProfile: (_, _) async => null,
        resolveProfilePath: pathFor,
        createTempFilePath: () async => p.join(tempDir.path, 'tmp2.yaml'),
        putProfile: (p0) => stored[p0.id] = p0,
        deleteProfile: (id) async => stored.remove(id),
        setCurrentProfileId: (id) => currentId = id,
        applyProfile: () async => false,
        saveOwnedProfileId: (id) async => ownedId = id,
      ),
      throwsA(isA<Exception>()),
    );
    expect(currentId, activated.id);
    expect(File(activatedPath).readAsStringSync(), 'mode: direct\n');
  });

  test(
    'serves runtime YAML via LAN HTTP token URL and stops cleanly',
    () async {
    final share = RuntimeLanShareServer();
    const yamlBody = 'mode: rule\nproxies:\n  - {name: HK}\n';
    final session = await share.start(
      yamlBody,
      bindAddress: InternetAddress.loopbackIPv4,
      advertiseIps: const ['127.0.0.1'],
    );
    addTearDown(share.stop);

    final client = HttpClient();
    addTearDown(client.close);

    final okReq = await client.getUrl(Uri.parse(session.primaryUrl));
    final okRes = await okReq.close();
    expect(okRes.statusCode, HttpStatus.ok);
    expect(await utf8.decodeStream(okRes), yamlBody);

    final badUrl = 'http://127.0.0.1:${session.port}/wrong/runtime.yaml';
    final badReq = await client.getUrl(Uri.parse(badUrl));
    final badRes = await badReq.close();
    expect(badRes.statusCode, HttpStatus.notFound);
    await badRes.drain<void>();

    await share.stop();
    expect(share.isRunning, isFalse);
  });

  test('merges subscriptions and preserves LAN + session overlays', () {
    const target = '''
mode: rule
proxies: []
proxy-groups:
  - name: 🚀 节点选择
    type: select
    proxies: []
rules:
  - MATCH,🚀 节点选择
''';
    const subA = '''
proxies:
  - {name: '🇭🇰 香港 01', server: a.example.com, type: ss, port: 443}
  - {name: '剩余流量：10GB', server: 1.1.1.1, type: ss, port: 443}
''';
    const subB = '''
proxies:
  - {name: '🇯🇵 日本', server: b.example.com, type: ss, port: 443}
''';
    final merged = mergeSubscriptionYamls(
      targetYamlRaw: target,
      sources: const [
        MergeSourceInput(label: 'SubA', rawYaml: subA),
        MergeSourceInput(label: 'SubB', rawYaml: subB),
      ],
      stats: ConnectivityStatsFile.empty,
    );
    expect(merged.proxyCount, 2);

    final overlay = buildSessionRulesOverlayYaml(
      baseRuntimeYaml: merged.yaml,
      rules: const [
        SessionRule(
          id: 'r1',
          ruleType: 'DOMAIN-SUFFIX',
          payload: 'corp.example',
          target: 'DIRECT',
        ),
      ],
      offlineMode: false,
      lanPolicy: const LanDevicePolicy(
        maxDevices: 3,
        overLimitAction: 'reject',
        blockedDevices: ['192.168.1.50'],
      ),
    );
    final doc = loadPlainYaml(overlay) as Map<String, Object?>;
    final topRules = (doc['rules'] as List).cast<String>();
    expect(topRules.first, 'DOMAIN-SUFFIX,corp.example,DIRECT');
    expect(topRules[1], 'MATCH,🚀 节点选择');
    final cfa = doc['clash-for-android'] as Map<String, Object?>;
    expect(cfa['lan-max-devices'], 3);
    expect(cfa['lan-blocked-devices'], ['192.168.1.50']);
  });
}
