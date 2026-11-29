import 'package:fl_clash/common/connectivity_stats.dart';
import 'package:fl_clash/common/proxy_region.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const mergeInclusionPrefKey = 'diy.profiles.mergeInclusion';
const localBackupKeepCount = 2;
const defaultTargetNodeGroupName = '🚀 节点选择';

final localBackupNamePattern = RegExp(
  r'^Local-backup-\d+$',
  caseSensitive: false,
);

final trafficNodeRegex = RegExp(
  r'剩余流量|套餐到期|traffic|expire',
  caseSensitive: false,
);

class MergeSourceInput {
  final String label;
  final String rawYaml;

  const MergeSourceInput({required this.label, required this.rawYaml});
}

class MergeProfileResult {
  final String yaml;
  final int proxyCount;
  final int droppedCount;
  final int sourceCount;

  const MergeProfileResult({
    required this.yaml,
    required this.proxyCount,
    required this.droppedCount,
    required this.sourceCount,
  });
}

class LocalBackupRotationPlan {
  final List<int> deleteIds;
  final int? renameTo0Id;
  final int? renameTo1Id;

  const LocalBackupRotationPlan({
    required this.deleteIds,
    this.renameTo0Id,
    this.renameTo1Id,
  });
}

bool isLocalMergeBackupProfile(Profile profile) {
  if (profile.type != ProfileType.file) {
    return false;
  }
  return localBackupNamePattern.hasMatch(profile.realLabel);
}

int findMergeTargetIndex(List<Profile> profiles) {
  for (var i = 0; i < profiles.length; i++) {
    final profile = profiles[i];
    if (profile.type == ProfileType.file &&
        !isLocalMergeBackupProfile(profile)) {
      return i;
    }
  }
  return -1;
}

Profile? findMergeTargetProfile(List<Profile> profiles) {
  final index = findMergeTargetIndex(profiles);
  return index >= 0 ? profiles[index] : null;
}

bool isMergeSourceAt(List<Profile> profiles, int index) {
  final targetIndex = findMergeTargetIndex(profiles);
  return targetIndex >= 0 &&
      index > targetIndex &&
      index < profiles.length &&
      profiles[index].type == ProfileType.url;
}

List<Profile> selectMergeSourceProfiles(
  List<Profile> profiles,
  Map<int, bool> inclusion,
) {
  final targetIndex = findMergeTargetIndex(profiles);
  if (targetIndex < 0) {
    return const [];
  }
  return [
    for (var i = targetIndex + 1; i < profiles.length; i++)
      if (profiles[i].type == ProfileType.url &&
          inclusion[profiles[i].id] != false)
        profiles[i],
  ];
}

bool isValidMergeProxyNode(Map<String, Object?> proxy) {
  final rawName = proxy['name'];
  if (rawName is! String || rawName.trim().isEmpty) {
    return false;
  }
  if (trafficNodeRegex.hasMatch(rawName)) {
    return false;
  }
  if (proxy['server'] == '127.0.0.1') {
    return false;
  }
  return true;
}

String buildMergedProxyName(String flag, String sourceName, int index) {
  final cleaned = sourceName.trim();
  final suffix = index.toString().padLeft(2, '0');
  if (cleaned.isEmpty) {
    return '$flag $suffix';
  }
  return '$flag $cleaned $suffix';
}

String ensureUniqueProxyName(String baseName, Set<String> usedNames) {
  if (usedNames.add(baseName)) {
    return baseName;
  }
  var duplicateIndex = 2;
  var nextName = '$baseName #$duplicateIndex';
  while (!usedNames.add(nextName)) {
    duplicateIndex++;
    nextName = '$baseName #$duplicateIndex';
  }
  return nextName;
}

LocalBackupRotationPlan planLocalBackupRotation(List<Profile> profiles) {
  final backups = [
    for (final profile in profiles)
      if (isLocalMergeBackupProfile(profile)) profile,
  ];
  backups.sort((a, b) {
    final timeA = a.lastUpdateDate?.millisecondsSinceEpoch ?? 0;
    final timeB = b.lastUpdateDate?.millisecondsSinceEpoch ?? 0;
    return timeB.compareTo(timeA);
  });
  final deleteIds = <int>[
    for (var i = localBackupKeepCount; i < backups.length; i++) backups[i].id,
  ];
  final renameTo1Id = backups.isNotEmpty ? backups[0].id : null;
  final renameTo0Id = backups.length > 1 ? backups[1].id : null;
  return LocalBackupRotationPlan(
    deleteIds: deleteIds,
    renameTo0Id: renameTo0Id,
    renameTo1Id: renameTo1Id,
  );
}

int _regionOrderRank(String name, List<String> customRegionOrder) {
  final flag = resolveProxyRegionFlag(name);
  if (flag == null) {
    return customRegionOrder.length;
  }
  final idx = customRegionOrder.indexOf(flag);
  return idx >= 0 ? idx : customRegionOrder.length;
}

List<Map<String, Object?>> _rankSourceProxies(
  List<Map<String, Object?>> proxies,
  ConnectivityScoreContext scoreContext,
  List<String> customRegionOrder,
) {
  if (proxies.length <= 1) {
    return proxies;
  }
  final decorated = [
    for (var i = 0; i < proxies.length; i++)
      (
        proxy: proxies[i],
        index: i,
        name: (proxies[i]['name'] as String).trim(),
        summary: scoreContext.summaryFor(proxies[i]['name'] as String),
      ),
  ];
  decorated.sort((a, b) {
    final scoreCmp = b.summary.rawScore.compareTo(a.summary.rawScore);
    if (scoreCmp != 0) return scoreCmp;
    final delayCmp = a.summary.effectiveDelayMs.compareTo(
      b.summary.effectiveDelayMs,
    );
    if (delayCmp != 0) return delayCmp;
    final rankA = _regionOrderRank(a.name, customRegionOrder);
    final rankB = _regionOrderRank(b.name, customRegionOrder);
    final rankCmp = rankA.compareTo(rankB);
    if (rankCmp != 0) return rankCmp;
    return a.index.compareTo(b.index);
  });
  return [for (final item in decorated) item.proxy];
}

MergeProfileResult mergeSubscriptionYamls({
  required String targetYamlRaw,
  required List<MergeSourceInput> sources,
  required ConnectivityStatsFile stats,
  List<String> customRegionOrder = defaultCustomProxyOrder,
  DateTime? now,
}) {
  final parsedTarget = loadPlainYaml(targetYamlRaw);
  if (parsedTarget is! Map) {
    throw const FormatException('Target profile content is invalid');
  }
  final targetMap = Map<String, Object?>.from(parsedTarget);
  final scoreContext = ConnectivityScoreContext.fromStats(stats, now: now);

  final generatedGroupNames = <String>[];
  final generatedProxies = <Map<String, Object?>>[];
  final usedNames = <String>{};
  var droppedCount = 0;

  for (final source in sources) {
    final parsedSource = loadPlainYaml(source.rawYaml);
    if (parsedSource is! Map) {
      continue;
    }
    final rawList = parsedSource['proxies'];
    if (rawList is! List) {
      continue;
    }
    final validProxies = <Map<String, Object?>>[];
    for (final item in rawList) {
      if (item is Map) {
        final proxy = Map<String, Object?>.from(item);
        if (isValidMergeProxyNode(proxy)) {
          validProxies.add(proxy);
        }
      }
    }
    final ranked = _rankSourceProxies(
      validProxies,
      scoreContext,
      customRegionOrder,
    );
    final flagCounters = <String, int>{};

    for (final proxy in ranked) {
      final rawName = (proxy['name'] as String).trim();
      final flag = resolveProxyRegionFlag(rawName);
      if (flag == null) {
        droppedCount++;
        continue;
      }
      final nextIndex = (flagCounters[flag] ?? 0) + 1;
      flagCounters[flag] = nextIndex;
      final baseName = buildMergedProxyName(flag, source.label, nextIndex);
      final uniqueName = ensureUniqueProxyName(baseName, usedNames);

      generatedGroupNames.add(uniqueName);
      generatedProxies.add({...proxy, 'name': uniqueName});
    }
  }

  if (generatedProxies.isEmpty) {
    throw const FormatException(
      'No valid proxies generated from source subscriptions',
    );
  }

  targetMap['proxies'] = generatedProxies;
  final rawGroups = targetMap['proxy-groups'];
  if (rawGroups is List) {
    final updatedGroups = <Object?>[];
    for (final item in rawGroups) {
      if (item is Map && item['name'] == defaultTargetNodeGroupName) {
        final updatedGroup = Map<String, Object?>.from(item);
        updatedGroup['proxies'] = List<String>.from(generatedGroupNames);
        updatedGroups.add(updatedGroup);
      } else {
        updatedGroups.add(item);
      }
    }
    targetMap['proxy-groups'] = updatedGroups;
  }

  return MergeProfileResult(
    yaml: yaml.encode(targetMap),
    proxyCount: generatedProxies.length,
    droppedCount: droppedCount,
    sourceCount: sources.length,
  );
}
