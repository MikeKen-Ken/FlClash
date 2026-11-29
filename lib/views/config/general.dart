import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/user_agents.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'general/port_form.dart';

class UaItem extends ConsumerWidget {
  const UaItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final globalUa = ref.watch(
      patchClashConfigProvider.select((state) => state.globalUa),
    );
    return ListItem.open(
      title: Text(appLocalizations.userAgent),
      subtitle: Text(globalUa ?? appLocalizations.defaultText),
      widget: const UserAgentsView(),
    );
  }
}

class DelayTestTimeoutItem extends ConsumerWidget {
  const DelayTestTimeoutItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigOptionsItem<int>(
      title: (l) => l.delayTestTimeout,
      options: delayTestTimeoutOptions,
      textBuilder: (value) => '$value ms',
      selector: appSettingProvider.select((state) => state.delayTestTimeout),
      onChanged: (ref, value) => ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(delayTestTimeout: value)),
    );
  }
}

class _RandomizePortItem extends ConsumerWidget {
  const _RandomizePortItem();

  @override
  Widget build(BuildContext context, ref) {
    final mixedPort = ref.watch(effectiveMixedPortProvider);
    final hasOverride = ref.watch(
      lanRuntimeOverridesProvider.select(
        (state) => state.mixedPortOverride != null,
      ),
    );
    return ListItem(
      title: const Text('Randomize safe port'),
      subtitle: Text(
        hasOverride
            ? 'Current: $mixedPort (override)'
            : 'Current: $mixedPort (script/YAML)',
      ),
      onTap: () {
        unawaited(_randomize(ref, mixedPort));
      },
    );
  }

  Future<void> _randomize(WidgetRef ref, int currentPort) async {
    final nextPort = await findAvailableSafeMixedPort(currentPort: currentPort);
    await ref
        .read(lanRuntimeOverridesProvider.notifier)
        .setMixedPortOverride(nextPort);
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mixedPort: nextPort));
    dialogs.showBanner(
      'Mixed port updated to $nextPort',
      level: BannerLevel.info,
    );
  }
}

class _AllowLanItem extends ConsumerWidget {
  const _AllowLanItem();

  @override
  Widget build(BuildContext context, ref) {
    final allowLan = ref.watch(effectiveAllowLanProvider);
    return ListItem.toggle(
      title: Text(context.appLocalizations.allowLan),
      value: allowLan,
      onChanged: (value) {
        unawaited(_onChanged(ref, value));
      },
    );
  }

  Future<void> _onChanged(WidgetRef ref, bool value) async {
    final appliedStrict = ref.read(appliedProfileNetworkProvider).strictRoute;
    final overrideStrict = ref
        .read(patchClashConfigProvider)
        .tunOverride
        .strictRoute;
    final hadStrict = appliedStrict || overrideStrict;
    await ref
        .read(lanRuntimeOverridesProvider.notifier)
        .setAllowLanOverride(
          value,
          disableStrictRouteForLan: value && hadStrict,
        );
    if (value && overrideStrict) {
      final current = ref.read(patchClashConfigProvider);
      ref.read(patchClashConfigProvider.notifier).value =
          applyAllowLanWithStrictRouteMutex(current, true);
    } else {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(allowLan: value));
    }
    if (value && hadStrict) {
      ref
          .read(setupActionProvider.notifier)
          .applyProfileDebounce(force: true, silence: true);
      dialogs.showBanner(
        'Strict route disabled while Allow LAN is enabled',
        level: BannerLevel.warning,
      );
    }
    if (!value) {
      unawaited(_closeRemoteLanConnections(ref));
    }
  }

  Future<void> _closeRemoteLanConnections(WidgetRef ref) async {
    try {
      final lanNotifier = ref.read(lanDevicePolicyProvider.notifier);
      final ips = await lanNotifier.fetchActiveRemoteDevices();
      for (final ip in ips) {
        await lanNotifier.disconnectIp(ip);
      }
    } catch (_) {
      // Ignore connection cleanup errors when core is disconnected.
    }
  }
}

class _LanEndpointItem extends ConsumerWidget {
  const _LanEndpointItem();

  @override
  Widget build(BuildContext context, ref) {
    final localIp = ref.watch(localIpProvider);
    final mixedPort = ref.watch(effectiveMixedPortProvider);
    final allowLan = ref.watch(effectiveAllowLanProvider);
    final endpoint = localIp != null && localIp.isNotEmpty
        ? '$localIp:$mixedPort'
        : null;
    final subtitleText = endpoint == null
        ? 'Local IP unavailable'
        : allowLan
        ? '$endpoint (tap to copy)'
        : '$endpoint (Allow LAN disabled)';
    return ListItem(
      title: const Text('LAN endpoint'),
      subtitle: Text(subtitleText),
      onTap: endpoint == null
          ? () => unawaited(
              ref.read(systemActionProvider.notifier).updateLocalIp(),
            )
          : () => unawaited(dialogs.copy(endpoint)),
      trailing: IconButton(
        tooltip: context.appLocalizations.copy,
        onPressed: endpoint == null
            ? null
            : () => unawaited(dialogs.copy(endpoint)),
        iconSize: 18,
        icon: const GlyphIcon(AppGlyphs.copy),
      ),
    );
  }
}

class PortItem extends ConsumerWidget {
  const PortItem({super.key});

  Future<void> handleShowPortForm(BuildContext context) async {
    await showFormSheet<void>(
      context: context,
      builder: (_) => const _PortForm(),
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final mixedPort = ref.watch(effectiveMixedPortProvider);
    final hasOverride = ref.watch(
      lanRuntimeOverridesProvider.select(
        (state) => state.mixedPortOverride != null,
      ),
    );
    return ListItem(
      title: Text(appLocalizations.port),
      subtitle: Text(
        hasOverride ? '$mixedPort (override)' : '$mixedPort (script/YAML)',
      ),
      onTap: () {
        handleShowPortForm(context);
      },
    );
  }
}

class AuthenticationItem extends ConsumerWidget {
  const AuthenticationItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigToggleItem(
      title: (l) => l.authentication,
      selector: networkSettingProvider.select(
        (state) => state.authentication.enable,
      ),
      onChanged: (ref, value) =>
          ref.read(networkSettingProvider.notifier).update((state) {
            var authentication = state.authentication.copyWith(enable: value);
            if (value && authentication.username.isEmpty) {
              authentication = authentication.copyWith(
                username: generateRandomSecret(8),
                password: generateRandomSecret(16),
              );
            }
            return state.copyWith(authentication: authentication);
          }),
    );
  }
}

class AuthenticationAccountItem extends ConsumerWidget {
  const AuthenticationAccountItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.account,
      maxLength: TextInputLimits.userName,
      selector: networkSettingProvider.select(
        (state) => state.authentication.username,
      ),
      // mihomo and the Dart proxy string both split user:pass on the first
      // colon, so a colon in the username breaks authentication.
      normalize: (value) => value.trim().replaceAll(':', ''),
      onChanged: (ref, value) => ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith.authentication(username: value)),
    );
  }
}

class AuthenticationPasswordItem extends ConsumerWidget {
  const AuthenticationPasswordItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.password,
      maxLength: TextInputLimits.password,
      selector: networkSettingProvider.select(
        (state) => state.authentication.password,
      ),
      normalize: (value) => value.trim(),
      onChanged: (ref, value) => ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith.authentication(password: value)),
    );
  }
}

class ExternalControllerSecretItem extends ConsumerWidget {
  const ExternalControllerSecretItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.externalControllerSecret,
      maxLength: TextInputLimits.password,
      selector: patchClashConfigProvider.select((state) => state.secret),
      normalize: (value) => value.trim(),
      onChanged: (ref, value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(secret: value)),
    );
  }
}

ConfigToggleItem _appSettingToggle({
  required ConfigLabel title,
  required bool Function(AppSettingProps state) select,
  required AppSettingProps Function(AppSettingProps state, bool value) update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: appSettingProvider.select(select),
    onChanged: (ref, value) => ref
        .read(appSettingProvider.notifier)
        .update((state) => update(state, value)),
  );
}

class GeneralView extends ConsumerWidget {
  const GeneralView({super.key});

  List<Widget> _startupItems() {
    return [
      if (system.isDesktop) ...[
        _appSettingToggle(
          title: (l) => l.autoLaunch,
          select: (state) => state.autoLaunch,
          update: (state, value) => state.copyWith(autoLaunch: value),
        ),
        _appSettingToggle(
          title: (l) => l.silentLaunch,
          select: (state) => state.silentLaunch,
          update: (state, value) => state.copyWith(silentLaunch: value),
        ),
      ],
      _appSettingToggle(
        title: (l) => l.autoRun,
        select: (state) => state.autoRun,
        update: (state, value) => state.copyWith(autoRun: value),
      ),
      if (system.isDesktop)
        _appSettingToggle(
          title: (l) => l.minimizeOnExit,
          select: (state) => state.minimizeOnExit,
          update: (state, value) => state.copyWith(minimizeOnExit: value),
        ),
    ];
  }

  List<Widget> _inboundItems() {
    return const [
      PortItem(),
      _RandomizePortItem(),
      _AllowLanItem(),
      _LanEndpointItem(),
    ];
  }

  List<Widget> _logItems() {
    return [
      _appSettingToggle(
        title: (l) => l.logcat,
        select: (state) => state.openLogs,
        update: (state, value) => state.copyWith(openLogs: value),
      ),
    ];
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    return BaseScaffold(
      title: appLocalizations.general,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: appLocalizations.startupAndBackground,
            items: _startupItems(),
            footer: appLocalizations.autoRunDesc,
          ),
          generateSection(
            title: appLocalizations.inbound,
            items: _inboundItems(),
          ),
          generateSection(
            title: appLocalizations.logsAndDiagnostics,
            items: _logItems(),
            footer: appLocalizations.logcatDesc,
            last: true,
          ),
        ],
      ),
    );
  }
}
