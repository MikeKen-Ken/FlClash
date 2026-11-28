import 'package:fl_clash/common/profile_global_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes global update interval options with 24h fallback', () {
    expect(globalUpdateIntervalOptions, [8, 16, 24, 48, 72, 168]);
    expect(normalizeGlobalUpdateHours(16), 16);
    expect(normalizeGlobalUpdateHours(12), 24);
  });

  test('evaluates disabled, future, and startup catch-up schedules', () {
    final nowMs = DateTime(2026, 11, 28, 12, 0).millisecondsSinceEpoch;
    const hourMs = 60 * 60 * 1000;

    final disabled = evaluateGlobalUpdateSchedule(
      enabled: false,
      intervalHours: 24,
      nextUpdateAtMs: nowMs - hourMs,
      nowMs: nowMs,
    );
    expect(disabled.shouldRunNow, isFalse);

    final initial = evaluateGlobalUpdateSchedule(
      enabled: true,
      intervalHours: 8,
      nextUpdateAtMs: 0,
      nowMs: nowMs,
    );
    expect(initial.shouldRunNow, isFalse);
    expect(initial.nextDeadlineMs, nowMs + 8 * hourMs);

    final future = evaluateGlobalUpdateSchedule(
      enabled: true,
      intervalHours: 24,
      nextUpdateAtMs: nowMs + 2 * hourMs,
      nowMs: nowMs,
    );
    expect(future.shouldRunNow, isFalse);
    expect(future.nextDeadlineMs, nowMs + 2 * hourMs);

    final catchUp = evaluateGlobalUpdateSchedule(
      enabled: true,
      intervalHours: 24,
      nextUpdateAtMs: nowMs - hourMs,
      nowMs: nowMs,
    );
    expect(catchUp.shouldRunNow, isTrue);
    expect(catchUp.isStartupCatchUp, isTrue);
    expect(catchUp.nextDeadlineMs, nowMs + 24 * hourMs);
  });
}
