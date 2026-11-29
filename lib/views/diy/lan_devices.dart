import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LanDevicesView extends ConsumerStatefulWidget {
  const LanDevicesView({super.key});

  @override
  ConsumerState<LanDevicesView> createState() => _LanDevicesViewState();
}

class _LanDevicesViewState extends ConsumerState<LanDevicesView> {
  List<String> _activeDevices = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDevices());
  }

  Future<void> _refreshDevices() async {
    if (_loading) return;
    setState(() {
      _loading = true;
    });
    try {
      final notifier = ref.read(lanDevicePolicyProvider.notifier);
      final devices = await notifier.fetchActiveRemoteDevices();
      if (!mounted) return;
      setState(() {
        _activeDevices = devices;
      });
    } catch (_) {
      // Ignore connection list errors when core is disconnected.
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _applyPolicy() async {
    final notifier = ref.read(lanDevicePolicyProvider.notifier);
    await globalState.safeRun(() async {
      await notifier.applyToCore();
      dialogs.showBanner('LAN policy applied', level: BannerLevel.success);
    });
  }

  Future<void> _mutateAndApply(Future<void> Function() mutate) async {
    await mutate();
    if (ref.read(currentProfileIdProvider) == null) {
      return;
    }
    try {
      await ref.read(lanDevicePolicyProvider.notifier).applyToCore();
    } catch (_) {
      // Ignore hot-apply failures when core is disconnected; state is saved.
    }
  }

  String _maxLabel(int value) => value == 0 ? 'Unlimited' : '$value';

  @override
  Widget build(BuildContext context) {
    final policy = ref.watch(lanDevicePolicyProvider);
    final notifier = ref.read(lanDevicePolicyProvider.notifier);
    return Scaffold(
      title: 'LAN devices',
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          onPressed: () {
            unawaited(_refreshDevices());
          },
          tooltip: 'Refresh',
          isLoading: _loading,
        ),
      ],
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: 'Policy',
            items: [
              ListItem<int>.options(
                title: const Text('Max LAN devices'),
                subtitle: Text(_maxLabel(policy.maxDevices)),
                options: lanMaxDevicesPresets,
                value: policy.maxDevices,
                textBuilder: _maxLabel,
                onChanged: (value) {
                  unawaited(
                    _mutateAndApply(() => notifier.setMaxDevices(value)),
                  );
                },
              ),
              ListItem<String>.options(
                title: const Text('Over-limit action'),
                subtitle: Text(policy.overLimitAction),
                options: lanOverLimitActions,
                value: policy.overLimitAction,
                textBuilder: (item) => item,
                onChanged: (value) {
                  unawaited(
                    _mutateAndApply(() => notifier.setOverLimitAction(value)),
                  );
                },
              ),
              ListItem(
                title: const Text('Apply LAN policy'),
                onTap: () {
                  unawaited(_applyPolicy());
                },
              ),
            ],
          ),
          generateSection(
            title: 'Active remote devices (${_activeDevices.length})',
            items: [
              if (_activeDevices.isEmpty)
                const ListItem(title: Text('No active remote LAN devices'))
              else
                for (final ip in _activeDevices)
                  ListItem(
                    title: Text(ip),
                    subtitle: const Text('Tap to block'),
                    onTap: () {
                      unawaited(
                        _mutateAndApply(() => notifier.blockDevice(ip)),
                      );
                    },
                  ),
            ],
          ),
          generateSection(
            title: 'Blocked devices (${policy.blockedDevices.length})',
            items: [
              if (policy.blockedDevices.isEmpty)
                const ListItem(title: Text('No blocked devices'))
              else
                for (final ip in policy.blockedDevices)
                  ListItem(
                    title: Text(ip),
                    subtitle: const Text('Tap to unblock'),
                    onTap: () {
                      unawaited(
                        _mutateAndApply(() => notifier.unblockDevice(ip)),
                      );
                    },
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
