const autoBackupEnabledPrefKey = 'diy.backup.autoEnabled';
const autoBackupHoursPrefKey = 'diy.backup.intervalHours';
const autoBackupNextAtPrefKey = 'diy.backup.nextAtMs';
const autoBackupLastAtPrefKey = 'diy.backup.lastSuccessAtMs';
const autoBackupIntervalOptionsHours = [12, 24, 48, 72, 168];
const defaultAutoBackupHours = 24;

int normalizeAutoBackupHours(int hours) {
  if (autoBackupIntervalOptionsHours.contains(hours)) {
    return hours;
  }
  return defaultAutoBackupHours;
}

/// Evaluates whether a wall-clock scheduled backup is due without sleep drift.
/// Always advances [nextDeadlineMs] strictly past [nowMs] when enabled.
({bool shouldRunNow, int nextDeadlineMs}) evaluateWallClockAutoBackup({
  required bool enabled,
  required int intervalHours,
  required int nextBackupAtMs,
  required int nowMs,
}) {
  if (!enabled) {
    return (shouldRunNow: false, nextDeadlineMs: 0);
  }
  final intervalMs = normalizeAutoBackupHours(intervalHours) * 3600 * 1000;
  if (nextBackupAtMs <= 0) {
    return (shouldRunNow: false, nextDeadlineMs: nowMs + intervalMs);
  }
  if (nowMs >= nextBackupAtMs) {
    return (shouldRunNow: true, nextDeadlineMs: nowMs + intervalMs);
  }
  return (shouldRunNow: false, nextDeadlineMs: nextBackupAtMs);
}
