import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

const runtimeLanShareDefaultTtl = Duration(seconds: 600);
const _tokenAlphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

bool isPrivateLanIpv4(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]);
  final b = int.tryParse(parts[1]);
  final c = int.tryParse(parts[2]);
  final d = int.tryParse(parts[3]);
  if (a == null || b == null || c == null || d == null) return false;
  if (a < 0 || a > 255 || b < 0 || b > 255) return false;
  if (c < 0 || c > 255 || d < 0 || d > 255) return false;
  if (a == 10) return true;
  if (a == 192 && b == 168) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  return false;
}

List<String> sortLanShareAddresses(Iterable<String> ips) {
  final unique = <String>[];
  final seen = <String>{};
  for (final raw in ips) {
    final ip = raw.trim();
    if (ip.isEmpty || ip == '0.0.0.0' || ip.startsWith('127.')) {
      continue;
    }
    if (seen.add(ip)) {
      unique.add(ip);
    }
  }
  final privateIps = <String>[];
  final otherIps = <String>[];
  for (final ip in unique) {
    if (isPrivateLanIpv4(ip)) {
      privateIps.add(ip);
    } else {
      otherIps.add(ip);
    }
  }
  return [...privateIps, ...otherIps];
}

List<String> buildLanShareUrls(Iterable<String> ips, int port, String token) {
  return [for (final ip in ips) 'http://$ip:$port/$token/runtime.yaml'];
}

String _randomToken([math.Random? random]) {
  final rng = random ?? math.Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 24; i++) {
    buffer.write(_tokenAlphabet[rng.nextInt(_tokenAlphabet.length)]);
  }
  return buffer.toString();
}

Future<List<String>> collectLocalShareIps() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    final rawIps = <String>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        rawIps.add(addr.address);
      }
    }
    final sorted = sortLanShareAddresses(rawIps);
    if (sorted.isNotEmpty) {
      return sorted;
    }
  } catch (_) {
    // Fall back to loopback when interface enumeration is unavailable.
  }
  return const ['127.0.0.1'];
}

class RuntimeLanShareSession {
  final int port;
  final String token;
  final List<String> urls;
  final DateTime expiresAt;

  const RuntimeLanShareSession({
    required this.port,
    required this.token,
    required this.urls,
    required this.expiresAt,
  });

  String get primaryUrl => urls.first;
}

class RuntimeLanShareServer {
  HttpServer? _server;
  Timer? _expiryTimer;

  bool get isRunning => _server != null;

  Future<RuntimeLanShareSession> start(
    String yamlContent, {
    Duration ttl = runtimeLanShareDefaultTtl,
    InternetAddress? bindAddress,
    List<String>? advertiseIps,
  }) async {
    await stop();
    final bytes = utf8.encode(yamlContent);
    final token = _randomToken();
    final bindTarget = bindAddress ?? InternetAddress.anyIPv4;
    final server = await HttpServer.bind(bindTarget, 0);
    _server = server;
    final expectedPath = '/$token/runtime.yaml';
    server.listen((request) async {
      if (request.method == 'GET' && request.uri.path == expectedPath) {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'text/yaml; charset=utf-8',
        );
        request.response.add(bytes);
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    _expiryTimer = Timer(ttl, () {
      unawaited(stop());
    });
    final ips = advertiseIps ?? await collectLocalShareIps();
    final urls = buildLanShareUrls(ips, server.port, token);
    return RuntimeLanShareSession(
      port: server.port,
      token: token,
      urls: urls,
      expiresAt: DateTime.now().add(ttl),
    );
  }

  Future<void> stop() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }
}
