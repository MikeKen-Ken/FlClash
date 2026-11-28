import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/runtime_lan_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sorts private LAN IPv4 addresses ahead of public addresses', () {
    expect(isPrivateLanIpv4('192.168.1.5'), isTrue);
    expect(isPrivateLanIpv4('10.0.0.2'), isTrue);
    expect(isPrivateLanIpv4('172.16.0.1'), isTrue);
    expect(isPrivateLanIpv4('172.32.0.1'), isFalse);
    expect(isPrivateLanIpv4('8.8.8.8'), isFalse);

    final sorted = sortLanShareAddresses([
      '127.0.0.1',
      '0.0.0.0',
      '100.64.0.1',
      '192.168.31.10',
      '10.0.0.8',
      '192.168.31.10',
    ]);
    expect(sorted, ['192.168.31.10', '10.0.0.8', '100.64.0.1']);
  });

  test('serves runtime YAML on token path and auto-stops after TTL', () async {
    final server = RuntimeLanShareServer();
    addTearDown(server.stop);

    const yamlText = 'mixed-port: 7890\nmode: rule\n';
    final session = await server.start(
      yamlText,
      ttl: const Duration(milliseconds: 250),
      bindAddress: InternetAddress.loopbackIPv4,
      advertiseIps: const ['127.0.0.1'],
    );
    expect(server.isRunning, isTrue);
    expect(session.urls, hasLength(1));

    final client = HttpClient();
    addTearDown(client.close);

    final okReq = await client.getUrl(Uri.parse(session.primaryUrl));
    final okRes = await okReq.close();
    expect(okRes.statusCode, HttpStatus.ok);
    final body = await utf8.decodeStream(okRes);
    expect(body, yamlText);

    final badUrl = Uri.parse('http://127.0.0.1:${session.port}/wrong.yaml');
    final badReq = await client.getUrl(badUrl);
    final badRes = await badReq.close();
    expect(badRes.statusCode, HttpStatus.notFound);
    await badRes.drain<void>();

    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(server.isRunning, isFalse);
  });
}
