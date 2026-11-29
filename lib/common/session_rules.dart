import 'package:fl_clash/common/lan_security.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/enum/enum.dart';

const supportedSessionRuleTypes = [
  'DOMAIN',
  'DOMAIN-SUFFIX',
  'DOMAIN-KEYWORD',
  'IP-CIDR',
  'PROCESS-NAME',
];

const defaultSessionRuleTargets = ['DIRECT', 'REJECT', 'PROXY'];

const proxyAdsRuleLine = 'RULE-SET,ads,REJECT';
const proxyAdsNameserverKey = 'rule-set:ads';

class SessionRule {
  final String id;
  final String ruleType;
  final String payload;
  final String target;

  const SessionRule({
    required this.id,
    required this.ruleType,
    required this.payload,
    required this.target,
  });

  String get clashRuleLine => '$ruleType,$payload,$target';

  Map<String, Object?> toClashJson() {
    return {
      'id': id,
      'rule-type': ruleType,
      'payload': payload,
      'target': target,
    };
  }

  @override
  bool operator ==(Object other) {
    return other is SessionRule &&
        other.id == id &&
        other.ruleType == ruleType &&
        other.payload == payload &&
        other.target == target;
  }

  @override
  int get hashCode => Object.hash(id, ruleType, payload, target);
}

String _resolveDirectModeTarget(Map<String, Object?> root) {
  final groups = root['proxy-groups'];
  if (groups is List) {
    for (final item in groups) {
      if (item is Map && item['name']?.toString() == 'Direct') {
        return 'Direct';
      }
    }
  }
  return 'DIRECT';
}

String _resolveGlobalModeTarget(Map<String, Object?> root) {
  final groups = root['proxy-groups'];
  if (groups is List) {
    final names = <String>[];
    for (final item in groups) {
      if (item is Map) {
        final name = item['name']?.toString().trim() ?? '';
        if (name.isNotEmpty) {
          names.add(name);
        }
      }
    }
    for (final preferred in const ['Auto', '🚀 节点选择']) {
      if (names.contains(preferred)) {
        return preferred;
      }
    }
    if (names.isNotEmpty) {
      return names.first;
    }
  }
  return 'DIRECT';
}

void _stripDnsNameserverPolicy(Map<String, Object?> root) {
  if (root['dns'] is! Map) {
    return;
  }
  final dns = Map<String, Object?>.from(root['dns'] as Map);
  dns.remove('nameserver-policy');
  root['dns'] = dns;
}

String buildSessionRulesOverlayYaml({
  required String baseRuntimeYaml,
  required List<SessionRule> rules,
  required bool offlineMode,
  Mode outboundMode = Mode.rule,
  bool adsBlockEnabled = true,
  LanDevicePolicy? lanPolicy,
}) {
  final parsed = loadPlainYaml(baseRuntimeYaml);
  final root = <String, Object?>{};
  if (parsed is Map) {
    for (final entry in parsed.entries) {
      root[entry.key.toString()] = entry.value;
    }
  }
  final rawCfa = root['clash-for-android'];
  final cfa = <String, Object?>{};
  if (rawCfa is Map) {
    for (final entry in rawCfa.entries) {
      cfa[entry.key.toString()] = entry.value;
    }
  }
  cfa['temporary-rules'] = [for (final r in rules) r.toClashJson()];
  if (lanPolicy != null) {
    cfa['lan-blocked-devices'] = List<String>.from(lanPolicy.blockedDevices);
    cfa['lan-max-devices'] = lanPolicy.maxDevices;
    cfa['lan-over-limit-action'] = lanPolicy.overLimitAction;
  }
  root['clash-for-android'] = cfa;

  if (offlineMode) {
    root['mode'] = 'rule';
    root['rules'] = <Object?>['MATCH,REJECT'];
    _stripDnsNameserverPolicy(root);
    return yaml.encode(root);
  }
  if (outboundMode == Mode.direct) {
    root['mode'] = 'rule';
    root['rules'] = <Object?>['MATCH,${_resolveDirectModeTarget(root)}'];
    _stripDnsNameserverPolicy(root);
    return yaml.encode(root);
  }
  if (outboundMode == Mode.global) {
    root['mode'] = 'rule';
    root['rules'] = <Object?>['MATCH,${_resolveGlobalModeTarget(root)}'];
    _stripDnsNameserverPolicy(root);
    return yaml.encode(root);
  }

  if (!adsBlockEnabled && root['dns'] is Map) {
    final dns = Map<String, Object?>.from(root['dns'] as Map);
    for (final policyKey in const [
      'nameserver-policy',
      'proxy-server-nameserver-policy',
    ]) {
      if (dns[policyKey] is Map) {
        final policy = Map<String, Object?>.from(dns[policyKey] as Map);
        policy.remove(proxyAdsNameserverKey);
        if (policy.isEmpty) {
          dns.remove(policyKey);
        } else {
          dns[policyKey] = policy;
        }
      }
    }
    root['dns'] = dns;
  }

  final sessionLines = <Object?>[for (final r in rules) r.clashRuleLine];
  if (sessionLines.isNotEmpty || !adsBlockEnabled) {
    final existingRules = <Object?>[];
    final rawRules = root['rules'];
    if (rawRules is List) {
      for (final item in rawRules) {
        if (!adsBlockEnabled && item.toString().trim() == proxyAdsRuleLine) {
          continue;
        }
        existingRules.add(item);
      }
    }
    root['rules'] = <Object?>[...sessionLines, ...existingRules];
  }
  return yaml.encode(root);
}
