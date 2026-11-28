import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/runtime_yaml_sync.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRuntimeWebDav implements WebDavTransferClient {
  final Map<String, Uint8List> objects = {};
  int? forcedStatusOnPrimary;

  @override
  Future<void> mkcol(String path) async {}

  @override
  Future<String> propfind(String path, {int depth = 1}) async => '';

  @override
  Future<void> putBytes(
    String path,
    List<int> bytes, {
    String contentType = 'application/octet-stream',
  }) async {
    objects[path] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List> getWithMaxBytes(
    String path, {
    required int maxBytes,
  }) async {
    if (path == runtimeYamlPrimaryPath && forcedStatusOnPrimary != null) {
      throw DAVException(
        method: 'GET',
        path: path,
        statusCode: forcedStatusOnPrimary,
      );
    }
    final data = objects[path];
    if (data == null) {
      throw DAVException(method: 'GET', path: path, statusCode: 404);
    }
    if (data.length > maxBytes) {
      throw DAVException(method: 'GET', path: path, statusCode: 413);
    }
    return data;
  }
}

void main() {
  test('enforces HTTPS and non-empty credentials for WebDAV transfer', () {
    expect(
      () => validateWebDavHttpsProps(null),
      throwsA(isA<MessageException>()),
    );
    expect(
      () => validateWebDavHttpsProps(
        const DAVProps(uri: 'http://dav.example.com', user: 'u', password: 'p'),
      ),
      throwsA(isA<MessageException>()),
    );
    expect(
      () => validateWebDavHttpsProps(
        const DAVProps(uri: 'https://dav.example.com', user: '', password: 'p'),
      ),
      throwsA(isA<MessageException>()),
    );
    final valid = validateWebDavHttpsProps(
      const DAVProps(uri: 'https://dav.example.com', user: 'u', password: 'p'),
    );
    expect(valid.uri, 'https://dav.example.com');
  });

  test('validates runtime YAML size, UTF-8, and mapping root', () {
    expect(
      () => validateRuntimeYamlBytes(Uint8List(0)),
      throwsA(isA<MessageException>()),
    );
    expect(
      () => validateRuntimeYamlBytes(Uint8List(runtimeYamlMaxBytes + 1)),
      throwsA(isA<MessageException>()),
    );
    expect(
      () => validateRuntimeYamlBytes(Uint8List.fromList(utf8.encode('- a\n'))),
      throwsA(isA<MessageException>()),
    );
    expect(
      validateRuntimeYamlBytes(Uint8List.fromList(utf8.encode('port: 7890\n'))),
      'port: 7890\n',
    );
  });

  test('uploads and downloads runtime YAML with legacy 404 fallback', () async {
    final client = _FakeRuntimeWebDav();
    const yaml = 'mixed-port: 7890\nmode: rule\n';

    await uploadRuntimeYamlToWebDav(client, yaml);
    expect(utf8.decode(client.objects[runtimeYamlPrimaryPath]!), yaml);
    expect(await downloadRuntimeYamlFromWebDav(client), yaml);

    client.objects.clear();
    client.objects[runtimeYamlLegacyPath] = Uint8List.fromList(
      utf8.encode('port: 7891\n'),
    );
    expect(await downloadRuntimeYamlFromWebDav(client), 'port: 7891\n');

    client.forcedStatusOnPrimary = 500;
    await expectLater(
      downloadRuntimeYamlFromWebDav(client),
      throwsA(isA<DAVException>()),
    );
  });
}
