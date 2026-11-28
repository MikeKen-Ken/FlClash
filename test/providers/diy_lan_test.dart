import 'package:fl_clash/providers/diy_lan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('persists LAN device limits and blocked IPs', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(lanDevicePolicyProvider.notifier);
    expect(container.read(lanDevicePolicyProvider).maxDevices, 0);

    await notifier.setMaxDevices(5);
    await notifier.setOverLimitAction('allow');
    await notifier.blockDevice('192.168.1.20');
    await notifier.blockDevice('192.168.1.20');

    final updated = container.read(lanDevicePolicyProvider);
    expect(updated.maxDevices, 5);
    expect(updated.overLimitAction, 'allow');
    expect(updated.blockedDevices, ['192.168.1.20']);

    await notifier.unblockDevice('192.168.1.20');
    expect(container.read(lanDevicePolicyProvider).blockedDevices, isEmpty);
  });
}
