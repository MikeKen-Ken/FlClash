import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/diy/connectivity_stats.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tab.dart';

class ProxiesView extends ConsumerStatefulWidget {
  const ProxiesView({super.key, this.picker = false});

  /// Leaves the bar only its search and delay test, for picking a proxy from a
  /// sheet.
  final bool picker;

  @override
  ConsumerState<ProxiesView> createState() => _ProxiesViewState();
}

class _ProxiesViewState extends ConsumerState<ProxiesView> {
  final GlobalKey<ProxiesTabViewState> _proxiesTabKey = GlobalKey();

  // The same instance on every build, so the bar changing with the current
  // group or its delay test leaves the page alone.
  late final _tabView = ProxiesTabView(key: _proxiesTabKey);
  bool _isTab = false;

  void _updateStyle(
    ProxiesStyleProps Function(ProxiesStyleProps state) update,
  ) {
    ref.read(proxiesStyleSettingProvider.notifier).update(update);
  }

  List<PopupMenuItem> _buildMenuItems(
    BuildContext context,
    ProxiesStyleProps style, {
    required bool connectivitySortEnabled,
    required int delayTimeoutMs,
    required int delayConcurrency,
    required int slowThresholdMs,
    required bool onlyStatisticsProxy,
    required bool offlineMode,
    required bool adsBlockEnabled,
    required BackgroundMonitorSettings monitorSettings,
  }) {
    final appLocalizations = context.appLocalizations;
    final sortNotifier = ref.read(connectivitySortEnabledProvider.notifier);
    final appSettingNotifier = ref.read(appSettingProvider.notifier);
    final concurrencyNotifier = ref.read(delayConcurrencyProvider.notifier);
    final slowThresholdNotifier = ref.read(slowNodeThresholdProvider.notifier);
    final sessionNotifier = ref.read(diySessionProvider.notifier);
    final monitorNotifier = ref.read(
      backgroundMonitorSettingsProvider.notifier,
    );
    return [
      _optionsMenuItem(
        glyph: AppGlyphs.appsList,
        label: appLocalizations.style,
        section: const PopupMenuSection(),
        options: ProxiesType.values,
        value: style.type,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(type: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.sort,
        label: appLocalizations.sort,
        options: ProxiesSortType.values,
        value: style.sortType,
        textOf: (type) => switch (type) {
          ProxiesSortType.none => appLocalizations.defaultText,
          ProxiesSortType.delay => appLocalizations.delay,
          ProxiesSortType.name => appLocalizations.name,
        },
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(sortType: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.dashboard,
        label: appLocalizations.layout,
        options: ProxiesLayout.values,
        value: style.layout,
        textOf: (layout) => switch (layout) {
          ProxiesLayout.tight => appLocalizations.tight,
          ProxiesLayout.standard => appLocalizations.standard,
          ProxiesLayout.loose => appLocalizations.loose,
        },
        onSelected: (layout) =>
            _updateStyle((state) => state.copyWith(layout: layout)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.textSize,
        label: appLocalizations.size,
        options: ProxyCardType.values,
        value: style.cardType,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(cardType: type)),
      ),
      if (style.type == ProxiesType.list)
        _optionsMenuItem(
          glyph: AppGlyphs.iconTile,
          label: appLocalizations.iconStyle,
          options: ProxiesIconStyle.values,
          value: style.iconStyle,
          textOf: (iconStyle) => switch (iconStyle) {
            ProxiesIconStyle.filled => appLocalizations.iconStyleFilled,
            ProxiesIconStyle.plain => appLocalizations.iconStylePlain,
            ProxiesIconStyle.hidden => appLocalizations.iconStyleHidden,
          },
          onSelected: (iconStyle) =>
              _updateStyle((state) => state.copyWith(iconStyle: iconStyle)),
        ),
      PopupMenuItem(
        glyph: AppGlyphs.eyeOff,
        label: appLocalizations.hideTimeoutProxies,
        checked: style.hideTimeoutProxies,
        section: const PopupMenuSection(),
        onPressed: () => _updateStyle(
          (state) =>
              state.copyWith(hideTimeoutProxies: !state.hideTimeoutProxies),
        ),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.sliders,
        label: 'DIY tools',
        section: const PopupMenuSection(),
        subItems: [
          PopupMenuItem(
            glyph: AppGlyphs.target,
            label: 'Connectivity score',
            checked: connectivitySortEnabled,
            onPressed: () {
              final next = !connectivitySortEnabled;
              unawaited(sortNotifier.setEnabled(next));
              if (next) {
                final stats =
                    ref.read(connectivityStatsProvider).asData?.value ??
                    ConnectivityStatsFile.empty;
                final core = ref.read(coreHandlerProvider);
                final groups = ref.read(groupsProvider);
                final customOrder = ref.read(customRegionOrderProvider);
                unawaited(
                  syncLiveConnectivityOrderToCore(
                    core,
                    groups,
                    stats,
                    customRegionOrder: customOrder,
                  ),
                );
              }
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.dataUsage,
            label: 'Connectivity stats & regions',
            onPressed: () {
              unawaited(
                BaseNavigator.push<void>(
                  context,
                  const ConnectivityStatsView(),
                ),
              );
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.block,
            label: 'Block Ads',
            checked: adsBlockEnabled,
            onPressed: () {
              unawaited(sessionNotifier.setAdsBlockEnabled(!adsBlockEnabled));
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.wifiOff,
            label: 'Offline mode',
            checked: offlineMode,
            onPressed: () {
              unawaited(sessionNotifier.setOfflineMode(!offlineMode));
            },
          ),
          _optionsMenuItem<int>(
            glyph: AppGlyphs.clock,
            label: 'Delay timeout',
            options: delayTimeoutPresetsMs,
            value: delayTimeoutMs,
            textOf: (ms) => '$ms ms',
            onSelected: (ms) {
              appSettingNotifier.update(
                (state) => state.copyWith(delayTestTimeout: ms),
              );
            },
          ),
          _optionsMenuItem<int>(
            glyph: AppGlyphs.sliders,
            label: 'Delay concurrency',
            options: delayConcurrencyPresets,
            value: delayConcurrency,
            textOf: (n) => '$n',
            onSelected: (n) {
              unawaited(concurrencyNotifier.setConcurrency(n));
            },
          ),
          _optionsMenuItem<int>(
            glyph: AppGlyphs.eyeOff,
            label: 'Hide slow nodes',
            options: slowNodeThresholdPresetsMs,
            value: slowThresholdMs,
            textOf: (ms) => ms == 0 ? 'Off' : '> $ms ms',
            onSelected: (ms) {
              unawaited(slowThresholdNotifier.setThresholdMs(ms));
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.dataUsage,
            label: 'Proxy-only traffic stats',
            checked: onlyStatisticsProxy,
            onPressed: () {
              appSettingNotifier.update(
                (state) =>
                    state.copyWith(onlyStatisticsProxy: !onlyStatisticsProxy),
              );
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.bolt,
            label: 'Close connections & test',
            onPressed: () {
              unawaited(_closeConnectionsAndTest());
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.speed,
            label: 'Site connectivity test',
            onPressed: () {
              unawaited(_runSiteConnectivityTest());
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.autoCheckUpdate,
            label: 'Auto-probe active node',
            checked: monitorSettings.autoProbeEnabled,
            onPressed: () {
              unawaited(
                monitorNotifier.update(
                  autoProbeEnabled: !monitorSettings.autoProbeEnabled,
                ),
              );
            },
          ),
          if (monitorSettings.autoProbeEnabled)
            _optionsMenuItem<int>(
              glyph: AppGlyphs.clock,
              label: 'Auto-probe interval',
              options: autoProbeIntervalPresetsSeconds,
              value: monitorSettings.intervalSeconds,
              textOf: (s) => '${s}s',
              onSelected: (s) {
                unawaited(monitorNotifier.update(intervalSeconds: s));
              },
            ),
          PopupMenuItem(
            glyph: AppGlyphs.info,
            label: 'Fallback switch alerts',
            checked: monitorSettings.fallbackNotifyEnabled,
            onPressed: () {
              unawaited(
                monitorNotifier.update(
                  fallbackNotifyEnabled: !monitorSettings.fallbackNotifyEnabled,
                ),
              );
            },
          ),
        ],
      ),
    ];
  }

  Future<void> _closeConnectionsAndTest() async {
    await ref.read(coreHandlerProvider).closeConnections();
    if (_isTab && _proxiesTabKey.currentState != null) {
      await _proxiesTabKey.currentState!.delayTestCurrentGroup();
      return;
    }
    final listState = ref.read(proxiesListStateProvider);
    final unfolded = [
      for (final group in listState.groups)
        if (listState.currentUnfoldSet.contains(group.name)) group,
    ];
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    if (unfolded.isNotEmpty) {
      await proxiesAction.delayTestGroups(unfolded);
    } else if (listState.groups.isNotEmpty) {
      await proxiesAction.delayTestPageGroup(listState.groups.first.name);
    }
  }

  Future<void> _runSiteConnectivityTest() async {
    final notifier = ref.read(siteProbeResultsProvider.notifier);
    final results = await globalState.loadingRun<List<SiteProbeResult>>(
      notifier.testAllSites,
      tag: LoadingTag.proxies,
      title: 'Site connectivity test',
    );
    if (results == null) return;
    final lines = <String>[];
    for (final item in results) {
      if (item.ok) {
        lines.add('${item.name}: ${item.latencyMs} ms');
      } else {
        lines.add('${item.name}: ${item.error ?? 'failed'}');
      }
    }
    unawaited(
      dialogs.showAlert(
        title: 'Site connectivity test',
        message: TextSpan(text: lines.join('\n')),
      ),
    );
  }

  IconButtonData? _buildPrimaryAction() {
    if (!_isTab) {
      return null;
    }
    final isDelayTesting = ref.watch(currentGroupDelayTestingProvider);
    return IconButtonData(
      glyph: AppGlyphs.bolt,
      onPressed: () {
        _proxiesTabKey.currentState?.delayTestCurrentGroup();
      },
      tooltip: context.appLocalizations.delayTest,
      isLoading: isDelayTesting,
    );
  }

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.proxies).notifier).value = value;
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      proxiesStyleSettingProvider.select(
        (state) => state.type == ProxiesType.tab,
      ),
      (prev, next) {
        if (prev != next) {
          setState(() {
            _isTab = next;
          });
        }
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(proxiesStyleSettingProvider);
    final connectivitySortEnabled = ref.watch(connectivitySortEnabledProvider);
    final delayTimeoutMs = ref.watch(
      appSettingProvider.select((state) => state.delayTestTimeout),
    );
    final delayConcurrency = ref.watch(delayConcurrencyProvider);
    final slowThresholdMs = ref.watch(slowNodeThresholdProvider);
    final onlyStatisticsProxy = ref.watch(
      appSettingProvider.select((state) => state.onlyStatisticsProxy),
    );
    final offlineMode = ref.watch(
      diySessionProvider.select((state) => state.offlineMode),
    );
    final adsBlockEnabled = ref.watch(
      diySessionProvider.select((state) => state.adsBlockEnabled),
    );
    final monitorSettings = ref.watch(backgroundMonitorSettingsProvider);
    final isLoading = ref.watch(loadingProvider(LoadingTag.proxies));
    final picker = widget.picker;
    final primaryAction = _buildPrimaryAction();
    return Scaffold(
      isLoading: isLoading,
      resizeToAvoidBottomInset: false,
      primaryAction: primaryAction,
      searchActions: [?primaryAction],
      iconActions: [
        if (_isTab && !picker)
          IconButtonData(
            glyph: AppGlyphs.locate,
            onPressed: () {
              _proxiesTabKey.currentState?.scrollToGroupSelected();
            },
            tooltip: context.appLocalizations.scrollToSelected,
          ),
      ],
      menuItems: picker
          ? const []
          : _buildMenuItems(
              context,
              style,
              connectivitySortEnabled: connectivitySortEnabled,
              delayTimeoutMs: delayTimeoutMs,
              delayConcurrency: delayConcurrency,
              slowThresholdMs: slowThresholdMs,
              onlyStatisticsProxy: onlyStatisticsProxy,
              offlineMode: offlineMode,
              adsBlockEnabled: adsBlockEnabled,
              monitorSettings: monitorSettings,
            ),
      title: context.appLocalizations.proxies,
      searchState: AppBarSearchState(onSearch: _onSearch),
      body: switch (style.type) {
        ProxiesType.tab => _tabView,
        ProxiesType.list => const ProxiesListView(),
      },
    );
  }
}

PopupMenuItem _optionsMenuItem<T>({
  required Glyph glyph,
  required String label,
  required List<T> options,
  required T value,
  required String Function(T option) textOf,
  required ValueSetter<T> onSelected,
  PopupMenuSection? section,
}) {
  return PopupMenuItem(
    glyph: glyph,
    label: label,
    section: section,
    subItems: [
      for (final option in options)
        PopupMenuItem(
          label: textOf(option),
          checked: option == value,
          onPressed: () => onSelected(option),
        ),
    ],
  );
}
