import 'package:dio/dio.dart';

const delayTimeoutPresetsMs = [250, 500, 1000, 3000, 5000];
const defaultDelayTimeoutPresetMs = 5000;
const delayConcurrencyPresets = [30, 50, 100, 150, 200];
const defaultDelayConcurrencyPreset = 50;
const delayConcurrencyPrefKey = 'diy.delayTestConcurrency';
const slowNodeThresholdPresetsMs = [0, 300, 500, 800, 1000, 1500, 2000];
const slowNodeThresholdPrefKey = 'diy.slowNodeThresholdMs';

typedef SiteConnectivityTarget = ({String name, String url});

const List<SiteConnectivityTarget> siteConnectivityTargets = [
  (name: 'Baidu', url: 'https://www.baidu.com'),
  (name: 'GitHub', url: 'https://github.com'),
  (name: 'Google', url: 'https://www.google.com/generate_204'),
];

class SiteProbeResult {
  final String name;
  final String url;
  final int? latencyMs;
  final bool ok;
  final String? error;

  const SiteProbeResult({
    required this.name,
    required this.url,
    required this.ok,
    this.latencyMs,
    this.error,
  });
}

Future<SiteProbeResult> probeSiteLatency(
  String name,
  String url, {
  Duration timeout = const Duration(seconds: 5),
  Dio? dio,
}) async {
  final client =
      dio ??
      Dio(
        BaseOptions(
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
          validateStatus: (_) => true,
        ),
      );
  final watch = Stopwatch()..start();
  try {
    final response = await client.get<Object?>(url);
    watch.stop();
    final code = response.statusCode ?? 0;
    final ok = code >= 200 && code < 400;
    return SiteProbeResult(
      name: name,
      url: url,
      ok: ok,
      latencyMs: watch.elapsedMilliseconds,
      error: ok ? null : 'HTTP $code',
    );
  } catch (error) {
    watch.stop();
    return SiteProbeResult(
      name: name,
      url: url,
      ok: false,
      error: error.toString(),
    );
  }
}
