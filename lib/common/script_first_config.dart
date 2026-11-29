import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';

const int defaultScriptFirstTunMtu = 1500;
const int _minTunMtu = 1280;
const int _maxTunMtu = 65535;

/// Read-only snapshot of network/TUN fields extracted from the post-script
/// profile config so UI, Android VpnService, and LAN controls reflect the
/// user's script/YAML without mutating or overriding it.
class ExtractedProfileNetworkConfig {
  final int? mixedPort;
  final bool allowLan;
  final bool ipv6;
  final bool strictRoute;
  final int tunMtu;
  final TunStack tunStack;
  final bool hasDnsHijack;
  final List<String> routeAddress;
  final List<String> routeExcludeAddress;

  const ExtractedProfileNetworkConfig({
    this.mixedPort,
    this.allowLan = false,
    this.ipv6 = false,
    this.strictRoute = false,
    this.tunMtu = defaultScriptFirstTunMtu,
    this.tunStack = TunStack.mixed,
    this.hasDnsHijack = false,
    this.routeAddress = const [],
    this.routeExcludeAddress = const [],
  });

  static const _listEquality = ListEquality<String>();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ExtractedProfileNetworkConfig &&
            other.mixedPort == mixedPort &&
            other.allowLan == allowLan &&
            other.ipv6 == ipv6 &&
            other.strictRoute == strictRoute &&
            other.tunMtu == tunMtu &&
            other.tunStack == tunStack &&
            other.hasDnsHijack == hasDnsHijack &&
            _listEquality.equals(other.routeAddress, routeAddress) &&
            _listEquality.equals(
              other.routeExcludeAddress,
              routeExcludeAddress,
            );
  }

  @override
  int get hashCode => Object.hash(
    mixedPort,
    allowLan,
    ipv6,
    strictRoute,
    tunMtu,
    tunStack,
    hasDnsHijack,
    _listEquality.hash(routeAddress),
    _listEquality.hash(routeExcludeAddress),
  );
}

int? _parsePort(Object? raw) {
  final value = switch (raw) {
    final int port => port,
    final num port when port == port.truncate() => port.toInt(),
    final String text => int.tryParse(text.trim()),
    _ => null,
  };
  if (value == null || value <= 0 || value > 65535) {
    return null;
  }
  return value;
}

int _parseTunMtu(Object? raw) {
  final value = switch (raw) {
    final int mtu => mtu,
    final num mtu when mtu == mtu.truncate() => mtu.toInt(),
    final String text => int.tryParse(text.trim()),
    _ => null,
  };
  if (value == null || value <= 0) {
    return defaultScriptFirstTunMtu;
  }
  return value.clamp(_minTunMtu, _maxTunMtu);
}

TunStack _parseTunStack(Object? raw) {
  final normalized = raw?.toString().trim().toLowerCase();
  if (normalized == null || normalized.isEmpty) {
    return TunStack.mixed;
  }
  for (final stack in TunStack.values) {
    if (stack.name.toLowerCase() == normalized) {
      return stack;
    }
  }
  return TunStack.mixed;
}

List<String> _parseStringList(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  final out = <String>[];
  for (final item in raw) {
    final text = item?.toString().trim() ?? '';
    if (text.isNotEmpty) {
      out.add(text);
    }
  }
  return out;
}

ExtractedProfileNetworkConfig extractProfileNetworkConfig(
  Map<dynamic, dynamic> rawConfig,
) {
  final rawTun = rawConfig['tun'];
  final tun = rawTun is Map ? rawTun : const <dynamic, dynamic>{};
  final rawHijack = tun['dns-hijack'];
  return ExtractedProfileNetworkConfig(
    mixedPort: _parsePort(rawConfig['mixed-port']),
    allowLan: rawConfig['allow-lan'] == true,
    ipv6: rawConfig['ipv6'] == true,
    strictRoute: tun['strict-route'] == true,
    tunMtu: _parseTunMtu(tun['mtu']),
    tunStack: _parseTunStack(tun['stack']),
    hasDnsHijack: rawHijack is List && rawHijack.isNotEmpty,
    routeAddress: _parseStringList(tun['route-address']),
    routeExcludeAddress: _parseStringList(tun['route-exclude-address']),
  );
}
