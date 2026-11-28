import 'package:dio/dio.dart';
import 'package:fl_clash/common/delay_toolkit.dart';
import 'package:fl_clash/providers/diy_delay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('persists delay concurrency presets cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(delayConcurrencyProvider),
      defaultDelayConcurrencyPreset,
    );
    await container.read(delayConcurrencyProvider.notifier).setConcurrency(150);
    expect(container.read(delayConcurrencyProvider), 150);

    await container.read(delayConcurrencyProvider.notifier).setConcurrency(999);
    expect(container.read(delayConcurrencyProvider), 150);
  });

  test('probes site latency using injectable Dio interceptor', () async {
    final dio = Dio();
    final okInterceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<Object?>(requestOptions: options, statusCode: 204),
        );
      },
    );
    dio.interceptors.add(okInterceptor);
    final res = await probeSiteLatency(
      'Google',
      'https://www.google.com/generate_204',
      dio: dio,
    );
    expect(res.ok, isTrue);
    expect(res.latencyMs, isNotNull);

    final failDio = Dio();
    final failInterceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.reject(DioException(requestOptions: options, error: 'timeout'));
      },
    );
    failDio.interceptors.add(failInterceptor);
    final failed = await probeSiteLatency(
      'GitHub',
      'https://github.com',
      dio: failDio,
    );
    expect(failed.ok, isFalse);
    expect(failed.error, isNotNull);
  });
}
