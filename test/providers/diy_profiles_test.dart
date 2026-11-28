import 'package:fl_clash/providers/diy_profiles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('persists merge inclusion toggles and global update settings', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final inclusionNotifier = container.read(mergeInclusionProvider.notifier);
    expect(inclusionNotifier.isIncluded(42), isTrue);
    await inclusionNotifier.toggle(42);
    expect(inclusionNotifier.isIncluded(42), isFalse);
    await inclusionNotifier.toggle(42);
    expect(inclusionNotifier.isIncluded(42), isTrue);

    final settings = container.read(globalUpdateSettingsProvider.notifier);
    expect(container.read(globalUpdateSettingsProvider).enabled, isFalse);
    await settings.setSettings(enabled: true, hours: 48);
    final updated = container.read(globalUpdateSettingsProvider);
    expect(updated.enabled, isTrue);
    expect(updated.hours, 48);
  });
}
