import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/common/connectivity_sync.dart';
import 'package:fl_clash/common/connectivity_sync_protocol.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeWebDav implements WebDavTransferClient {
  final Map<String, Uint8List> files = {};
  final Set<String> mkcolPaths = {};
  final Set<String> failPutPaths = {};

  @override
  Future<void> mkcol(String path) async {
    mkcolPaths.add(path);
  }

  @override
  Future<String> propfind(String path, {int depth = 1}) async {
    final prefix = path.endsWith('/') ? path : '$path/';
    final buffer = StringBuffer('<D:multistatus>');
    for (final key in files.keys) {
      if (key.startsWith(prefix)) {
        buffer.write('<D:response><D:href>/$key</D:href></D:response>');
      }
    }
    buffer.write('</D:multistatus>');
    return buffer.toString();
  }

  @override
  Future<void> putBytes(
    String path,
    List<int> bytes, {
    String contentType = 'application/octet-stream',
  }) async {
    if (failPutPaths.contains(path)) {
      throw DAVException(method: 'PUT', path: path, statusCode: 503);
    }
    files[path] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List> getWithMaxBytes(
    String path, {
    required int maxBytes,
  }) async {
    final data = files[path];
    if (data == null) {
      throw DAVException(method: 'GET', path: path, statusCode: 404);
    }
    if (data.length > maxBytes) {
      throw DAVException(method: 'GET', path: path, statusCode: 413);
    }
    return data;
  }
}

String _dayKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

Future<ConnectivityStatsFile> _writeLocalStats(
  String homeDir,
  Map<String, ProxyConnectivityEntry> data,
) async {
  final file = File(p.join(homeDir, connectivityStatsFileName));
  final model = ConnectivityStatsFile(version: 2, data: data);
  await file.writeAsString(json.encode(model.toJson()), flush: true);
  return model;
}

void main() {
  test('parses PROPFIND hrefs and checks device limits', () {
    const xml = '''
<D:multistatus xmlns:D="DAV:">
  <D:response><D:href>/clash-connectivity-sync/v2/devices/</D:href></D:response>
  <D:response><D:href>/clash-connectivity-sync/v2/devices/dev_A-0.json</D:href></D:response>
  <D:response><D:href>/clash-connectivity-sync/v2/devices/dev_A-1.json</D:href></D:response>
  <D:response><D:href>/clash-connectivity-sync/v2/devices/bad-9.json</D:href></D:response>
</D:multistatus>''';
    final refs = listRemoteSnapshotRefs(parseWebDavPropfindHrefs(xml));
    expect(refs, const [
      RemoteSnapshotRef(deviceId: 'dev_A', slot: 0),
      RemoteSnapshotRef(deviceId: 'dev_A', slot: 1),
    ]);
    final maxRefs = [
      for (var i = 0; i < connectivitySyncMaxDevices; i++)
        RemoteSnapshotRef(deviceId: 'dev_$i', slot: 0),
    ];
    expect(isSyncDeviceLimitExceeded(maxRefs, 'other_dev'), isTrue);
    expect(isSyncDeviceLimitExceeded(maxRefs, 'dev_0'), isFalse);
  });

  test('merges remote contributions and skips corrupt devices', () async {
    final homeDir = await Directory.systemTemp.createTemp('sync_merge_');
    addTearDown(() => homeDir.delete(recursive: true));

    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    final oldDay = _dayKey(now.subtract(const Duration(days: 35)));

    await _writeLocalStats(homeDir.path, {
      'HK-01': ProxyConnectivityEntry(
        days: {
          today: const DayConnectivityCounts(
            success: 5,
            failure: 1,
            delaySum: 5500,
          ),
          oldDay: const DayConnectivityCounts(success: 9, failure: 0),
        },
        lastSuccessAt: 1000,
      ),
    });

    final client = _FakeWebDav();
    final remoteSnap = DeviceSnapshot(
      v: 2,
      deviceId: 'remote-pc',
      revision: 3,
      slot: 1,
      updatedAt: 2000,
      resets: const {},
      generations: const {},
      data: {
        'JP-01': ProxyConnectivityEntry(
          days: {
            today: const DayConnectivityCounts(
              success: 8,
              failure: 0,
              delaySum: 720,
            ),
          },
          lastSuccessAt: 2000,
        ),
      },
      deviceName: 'Windows PC',
    );
    client.files['clash-connectivity-sync/v2/devices/remote-pc-1.json'] =
        Uint8List.fromList(utf8.encode(json.encode(remoteSnap.toJson())));
    client.files['clash-connectivity-sync/v2/devices/corrupt-0.json'] =
        Uint8List.fromList(utf8.encode('{not-json'));

    final result = await syncConnectivityStats(
      client: client,
      homeDir: homeDir.path,
      deviceName: 'Android Phone',
      now: now,
    );

    expect(result.skipped, hasLength(1));
    expect(result.pulled.single.device, 'Windows PC');
    expect(result.proxyCount, 2);

    final merged = await loadConnectivityStats(homeDir.path);
    expect(merged.data['HK-01']?.days[oldDay], isNull);
    expect(merged.data['HK-01']?.days[today]?.success, 5);
    expect(merged.data['JP-01']?.days[today]?.success, 8);
  });

  test('enforces reset-wins gossip across devices', () async {
    final dirA = await Directory.systemTemp.createTemp('sync_a_');
    final dirB = await Directory.systemTemp.createTemp('sync_b_');
    addTearDown(() async {
      await dirA.delete(recursive: true);
      await dirB.delete(recursive: true);
    });

    final now = DateTime(2026, 11, 28, 12, 0);
    final today = _dayKey(now);
    await _writeLocalStats(dirA.path, {
      'NodeA': ProxyConnectivityEntry(
        days: {today: const DayConnectivityCounts(success: 4)},
      ),
    });
    await _writeLocalStats(dirB.path, {
      'NodeA': ProxyConnectivityEntry(
        days: {today: const DayConnectivityCounts(success: 7)},
      ),
    });

    final client = _FakeWebDav();
    await syncConnectivityStats(client: client, homeDir: dirA.path, now: now);
    await resetConnectivityStats(dirA.path, now: now);
    await syncConnectivityStats(client: client, homeDir: dirA.path, now: now);
    await syncConnectivityStats(client: client, homeDir: dirB.path, now: now);

    final statsB = await loadConnectivityStats(dirB.path);
    expect(statsB.data, isEmpty);
  });

  test('preserves reset watermarks when upload fails', () async {
    final homeDir = await Directory.systemTemp.createTemp('sync_put_fail_');
    addTearDown(() => homeDir.delete(recursive: true));

    final now = DateTime(2026, 11, 28, 12, 0);
    await _writeLocalStats(homeDir.path, const {});

    final client = _FakeWebDav();
    const initialState = ConnectivitySyncState(deviceId: 'own-dev');
    final stateFile = File(p.join(homeDir.path, connectivitySyncStateFileName));
    await stateFile.writeAsString(json.encode(initialState.toJson()));
    final fileName = snapshotFileName(initialState.deviceId, 1);
    final path = '$connectivitySyncRemoteDevicesDir/$fileName';
    client.failPutPaths.add(path);

    const resetGen = ResetGeneration(counter: 1, deviceId: 'peer-1');
    const peerSnap = DeviceSnapshot(
      v: 2,
      deviceId: 'peer-1',
      revision: 2,
      slot: 0,
      updatedAt: 1000,
      resets: {},
      generations: {},
      data: {},
      clearAll: resetGen,
    );
    client.files['clash-connectivity-sync/v2/devices/peer-1-0.json'] =
        Uint8List.fromList(utf8.encode(json.encode(peerSnap.toJson())));

    await expectLater(
      syncConnectivityStats(client: client, homeDir: homeDir.path, now: now),
      throwsA(isA<DAVException>()),
    );

    final afterFail = await loadConnectivitySyncState(homeDir.path, now: now);
    expect(afterFail.revision, 0);
    expect(afterFail.clearAll, resetGen);
  });
}
