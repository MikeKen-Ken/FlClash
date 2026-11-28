import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fl_clash/common/proxy_region.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;

const connectivityStatsFileName = 'proxy-connectivity-stats.json';
const connectivityRetentionDays = 30;
const connectivityDecayHalfLifeDays = 3.0;
const connectivityPriorVirtualSamples = 20.0;
const connectivityFallbackDelayMs = 400.0;
const connectivityReferenceDelayMs = 400.0;
const connectivityFailurePenaltyMs = 5000.0;

class DayConnectivityCounts {
  final int success;
  final int failure;
  final int delaySum;

  const DayConnectivityCounts({
    this.success = 0,
    this.failure = 0,
    this.delaySum = 0,
  });

  factory DayConnectivityCounts.fromJson(Map<String, dynamic> json) {
    return DayConnectivityCounts(
      success: (json['s'] as num?)?.toInt() ?? 0,
      failure: (json['f'] as num?)?.toInt() ?? 0,
      delaySum: (json['ds'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {'s': success, 'f': failure, if (delaySum > 0) 'ds': delaySum};
  }
}

class ProxyConnectivityEntry {
  final Map<String, DayConnectivityCounts> days;
  final int lastSuccessAt;

  const ProxyConnectivityEntry({
    this.days = const {},
    this.lastSuccessAt = 0,
  });

  factory ProxyConnectivityEntry.fromJson(Map<String, dynamic> json) {
    final rawDays = json['days'] as Map? ?? const {};
    final parsedDays = <String, DayConnectivityCounts>{};
    for (final entry in rawDays.entries) {
      if (entry.key is String && entry.value is Map) {
        parsedDays[entry.key as String] = DayConnectivityCounts.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    return ProxyConnectivityEntry(
      days: parsedDays,
      lastSuccessAt: (json['ls'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'days': {
        for (final entry in days.entries) entry.key: entry.value.toJson(),
      },
      if (lastSuccessAt > 0) 'ls': lastSuccessAt,
    };
  }
}

class ConnectivityStatsFile {
  final int version;
  final Map<String, ProxyConnectivityEntry> data;
  final Object? rawSync;

  const ConnectivityStatsFile({
    this.version = 2,
    this.data = const {},
    this.rawSync,
  });

  static const empty = ConnectivityStatsFile();

  factory ConnectivityStatsFile.fromJson(Map<String, dynamic> json) {
    final version = (json['v'] as num?)?.toInt() ?? 0;
    if (version != 2) {
      return empty;
    }
    final rawData = json['data'] as Map? ?? const {};
    final parsed = <String, ProxyConnectivityEntry>{};
    for (final entry in rawData.entries) {
      if (entry.key is String && entry.value is Map) {
        parsed[entry.key as String] = ProxyConnectivityEntry.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    return ConnectivityStatsFile(
      version: 2,
      data: parsed,
      rawSync: json['_sync'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'v': 2,
      'data': {
        for (final entry in data.entries) entry.key: entry.value.toJson(),
      },
      if (rawSync != null) '_sync': rawSync,
    };
  }
}

class WeightedConnectivityStats {
  final double success;
  final double failure;
  final double delaySum;

  const WeightedConnectivityStats({
    this.success = 0,
    this.failure = 0,
    this.delaySum = 0,
  });

  double get trials => success + failure;

  double get effectiveDelaySum =>
      delaySum > 0 ? delaySum : failure * connectivityFailurePenaltyMs;
}

class ConnectivityScoreSummary {
  final int score;
  final double rawScore;
  final double effectiveDelayMs;
  final double weightedSuccess;
  final double weightedFailure;
  final int lastSuccessAt;

  const ConnectivityScoreSummary({
    required this.score,
    required this.rawScore,
    required this.effectiveDelayMs,
    required this.weightedSuccess,
    required this.weightedFailure,
    required this.lastSuccessAt,
  });
}

ConnectivityStatsFile parseConnectivityStatsJson(String raw) {
  if (raw.trim().isEmpty) {
    return ConnectivityStatsFile.empty;
  }
  try {
    final decoded = json.decode(raw);
    if (decoded is! Map) {
      return ConnectivityStatsFile.empty;
    }
    return ConnectivityStatsFile.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {
    return ConnectivityStatsFile.empty;
  }
}

Future<ConnectivityStatsFile> loadConnectivityStats(String homeDir) async {
  if (homeDir.isEmpty) {
    return ConnectivityStatsFile.empty;
  }
  final file = File(p.join(homeDir, connectivityStatsFileName));
  try {
    if (!await file.exists()) {
      return ConnectivityStatsFile.empty;
    }
    final raw = await file.readAsString();
    return parseConnectivityStatsJson(raw);
  } catch (_) {
    return ConnectivityStatsFile.empty;
  }
}

Future<void> clearConnectivityStatsFile(String homeDir) async {
  if (homeDir.isEmpty) {
    return;
  }
  final path = p.join(homeDir, connectivityStatsFileName);
  final file = File(path);
  ConnectivityStatsFile existing = ConnectivityStatsFile.empty;
  try {
    if (await file.exists()) {
      existing = parseConnectivityStatsJson(await file.readAsString());
    }
  } catch (_) {
    existing = ConnectivityStatsFile.empty;
  }
  final cleared = ConnectivityStatsFile(
    version: 2,
    data: const {},
    rawSync: existing.rawSync,
  );
  await file.parent.create(recursive: true);
  final tmpFile = File('$path.tmp.${DateTime.now().microsecondsSinceEpoch}');
  await tmpFile.writeAsString(json.encode(cleared.toJson()), flush: true);
  await tmpFile.rename(path);
}

DateTime _dateOnly(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime? _parseDayKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) {
    return null;
  }
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) {
    return null;
  }
  return DateTime(year, month, day);
}

double connectivityDecayWeight(int ageDays) {
  if (ageDays < 0 || ageDays >= connectivityRetentionDays) {
    return 0.0;
  }
  if (connectivityDecayHalfLifeDays <= 0) {
    return ageDays == 0 ? 1.0 : 0.0;
  }
  return math.pow(0.5, ageDays / connectivityDecayHalfLifeDays).toDouble();
}

WeightedConnectivityStats sumWeightedDays(
  Map<String, DayConnectivityCounts> days,
  DateTime today,
) {
  var success = 0.0;
  var failure = 0.0;
  var delaySum = 0.0;
  final baseDay = _dateOnly(today);
  for (final entry in days.entries) {
    final parsed = _parseDayKey(entry.key);
    if (parsed == null) {
      continue;
    }
    final ageDays = baseDay.difference(parsed).inDays;
    final weight = connectivityDecayWeight(ageDays);
    if (weight <= 0) {
      continue;
    }
    success += entry.value.success * weight;
    failure += entry.value.failure * weight;
    delaySum += entry.value.delaySum * weight;
  }
  return WeightedConnectivityStats(
    success: success,
    failure: failure,
    delaySum: delaySum,
  );
}

class ConnectivityScoreContext {
  final Map<String, WeightedConnectivityStats> weightedByName;
  final Map<String, int> lastSuccessByName;
  final double priorEffectiveDelayMs;

  ConnectivityScoreContext._({
    required this.weightedByName,
    required this.lastSuccessByName,
    required this.priorEffectiveDelayMs,
  });

  factory ConnectivityScoreContext.fromStats(
    ConnectivityStatsFile stats, {
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final weightedByName = <String, WeightedConnectivityStats>{};
    final lastSuccessByName = <String, int>{};
    var totalDelay = 0.0;
    var totalTrials = 0.0;
    for (final entry in stats.data.entries) {
      final weighted = sumWeightedDays(entry.value.days, today);
      if (weighted.trials > 0) {
        weightedByName[entry.key] = weighted;
        totalDelay += weighted.effectiveDelaySum;
        totalTrials += weighted.trials;
      }
      if (entry.value.lastSuccessAt > 0) {
        lastSuccessByName[entry.key] = entry.value.lastSuccessAt;
      }
    }
    final prior = totalTrials > 0
        ? (totalDelay / totalTrials)
        : connectivityFallbackDelayMs;
    final safePrior = prior.isFinite && prior >= 0
        ? prior
        : connectivityFallbackDelayMs;
    return ConnectivityScoreContext._(
      weightedByName: weightedByName,
      lastSuccessByName: lastSuccessByName,
      priorEffectiveDelayMs: safePrior,
    );
  }

  ConnectivityScoreSummary summaryFor(String proxyName) {
    final weighted =
        weightedByName[proxyName] ?? const WeightedConnectivityStats();
    final hasValidPrior =
        priorEffectiveDelayMs.isFinite && priorEffectiveDelayMs > 0;
    final prior = hasValidPrior
        ? priorEffectiveDelayMs
        : connectivityFallbackDelayMs;
    final effectiveDelayMs =
        (weighted.effectiveDelaySum + connectivityPriorVirtualSamples * prior) /
        (weighted.trials + connectivityPriorVirtualSamples);
    final rawScore =
        1.0 / (1.0 + effectiveDelayMs / connectivityReferenceDelayMs);
    return ConnectivityScoreSummary(
      score: (rawScore * 100).round().clamp(0, 100),
      rawScore: rawScore,
      effectiveDelayMs: effectiveDelayMs,
      weightedSuccess: weighted.success,
      weightedFailure: weighted.failure,
      lastSuccessAt: lastSuccessByName[proxyName] ?? 0,
    );
  }
}

int _regionPriorityIndex(String proxyName, List<String> customRegionOrder) {
  final flag = resolveProxyRegionFlag(proxyName);
  if (flag == null) {
    return customRegionOrder.length;
  }
  final index = customRegionOrder.indexOf(flag);
  return index >= 0 ? index : customRegionOrder.length;
}

List<Proxy> sortProxiesByConnectivity({
  required List<Proxy> proxies,
  required ConnectivityStatsFile stats,
  List<String> customRegionOrder = defaultCustomProxyOrder,
  DateTime? now,
  bool preserveDirectFirst = false,
}) {
  if (proxies.length <= 1) {
    return proxies;
  }
  final context = ConnectivityScoreContext.fromStats(stats, now: now);
  final decorated = [
    for (var i = 0; i < proxies.length; i++)
      (
        proxy: proxies[i],
        index: i,
        summary: context.summaryFor(proxies[i].name),
        regionRank: _regionPriorityIndex(proxies[i].name, customRegionOrder),
      ),
  ];
  decorated.sort((a, b) {
    if (preserveDirectFirst) {
      final aDirect = a.proxy.name == 'DIRECT';
      final bDirect = b.proxy.name == 'DIRECT';
      if (aDirect != bDirect) {
        return aDirect ? -1 : 1;
      }
    }
    final scoreCmp = b.summary.rawScore.compareTo(a.summary.rawScore);
    if (scoreCmp != 0) {
      return scoreCmp;
    }
    final aDelay = a.summary.effectiveDelayMs;
    final bDelay = b.summary.effectiveDelayMs;
    final delayCmp = aDelay.compareTo(bDelay);
    if (delayCmp != 0) {
      return delayCmp;
    }
    final regionCmp = a.regionRank.compareTo(b.regionRank);
    if (regionCmp != 0) {
      return regionCmp;
    }
    return a.index.compareTo(b.index);
  });
  return [for (final item in decorated) item.proxy];
}
