const globalUpdateIntervalOptions = [8, 16, 24, 48, 72, 168];
const defaultGlobalUpdateHours = 24;
const globalUpdateEnabledPrefKey = 'diy.profiles.globalUpdateEnabled';
const globalUpdateHoursPrefKey = 'diy.profiles.globalUpdateIntervalHours';
const globalUpdateNextAtPrefKey = 'diy.profiles.globalNextUpdateAt';

class GlobalUpdateDecision {
  final bool shouldRunNow;
  final bool isStartupCatchUp;
  final int nextDeadlineMs;

  const GlobalUpdateDecision({
    required this.shouldRunNow,
    required this.isStartupCatchUp,
    required this.nextDeadlineMs,
  });
}

int normalizeGlobalUpdateHours(int hours) {
  if (globalUpdateIntervalOptions.contains(hours)) {
    return hours;
  }
  return defaultGlobalUpdateHours;
}

GlobalUpdateDecision evaluateGlobalUpdateSchedule({
  required bool enabled,
  required int intervalHours,
  required int nextUpdateAtMs,
  required int nowMs,
}) {
  if (!enabled) {
    return const GlobalUpdateDecision(
      shouldRunNow: false,
      isStartupCatchUp: false,
      nextDeadlineMs: 0,
    );
  }
  final hours = normalizeGlobalUpdateHours(intervalHours);
  final intervalMs = Duration(hours: hours).inMilliseconds;
  if (nextUpdateAtMs <= 0) {
    return GlobalUpdateDecision(
      shouldRunNow: false,
      isStartupCatchUp: false,
      nextDeadlineMs: nowMs + intervalMs,
    );
  }
  if (nowMs >= nextUpdateAtMs) {
    return GlobalUpdateDecision(
      shouldRunNow: true,
      isStartupCatchUp: true,
      nextDeadlineMs: nowMs + intervalMs,
    );
  }
  return GlobalUpdateDecision(
    shouldRunNow: false,
    isStartupCatchUp: false,
    nextDeadlineMs: nextUpdateAtMs,
  );
}
