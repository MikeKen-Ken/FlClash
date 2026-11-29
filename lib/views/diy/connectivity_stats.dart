import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ConnectivityStatsView extends ConsumerStatefulWidget {
  const ConnectivityStatsView({super.key});

  @override
  ConsumerState<ConnectivityStatsView> createState() =>
      _ConnectivityStatsViewState();
}

class _ConnectivityStatsViewState extends ConsumerState<ConnectivityStatsView> {
  Future<void> _syncOrderToCoreIfEnabled() async {
    if (!ref.read(connectivitySortEnabledProvider)) return;
    final stats =
        ref.read(connectivityStatsProvider).asData?.value ??
        ConnectivityStatsFile.empty;
    final core = ref.read(coreHandlerProvider);
    final groups = ref.read(groupsProvider);
    final customOrder = ref.read(customRegionOrderProvider);
    await syncLiveConnectivityOrderToCore(
      core,
      groups,
      stats,
      customRegionOrder: customOrder,
    );
  }

  Future<void> _syncWebDav() async {
    final res = await globalState.loadingRun<ConnectivitySyncResult>(
      ref.read(diySyncActionProvider.notifier).syncConnectivityStatsNow,
      tag: LoadingTag.proxies,
      title: 'Sync connectivity statistics',
    );
    if (res == null) return;
    dialogs.showBanner(
      'Synced ${res.proxyCount} proxies across ${res.deviceCount} devices.',
      level: BannerLevel.success,
    );
  }

  Future<void> _clearStats() async {
    const prompt =
        'Clear all local connectivity statistics and advance the reset '
        'watermark for WebDAV sync?';
    final confirmed = await dialogs.showMessage(
      title: 'Clear connectivity statistics',
      destructive: true,
      message: const TextSpan(text: prompt),
    );
    if (confirmed != true) return;
    await ref.read(diySyncActionProvider.notifier).clearConnectivityStatsNow();
    dialogs.showBanner(
      'Connectivity statistics cleared.',
      level: BannerLevel.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final customOrder = ref.watch(customRegionOrderProvider);
    final statsAsync = ref.watch(connectivityStatsProvider);
    final stats = statsAsync.asData?.value ?? ConnectivityStatsFile.empty;
    final dav = ref.watch(davSettingProvider);
    final orderNotifier = ref.read(customRegionOrderProvider.notifier);
    final remainingRegions = [
      for (final flag in knownRegionFlags)
        if (!customOrder.contains(flag)) flag,
    ];

    final scoreContext = ConnectivityScoreContext.fromStats(stats);
    final entries = [
      for (final name in stats.data.keys)
        (
          name: name,
          entry: stats.data[name]!,
          summary: scoreContext.summaryFor(name),
        ),
    ];
    entries.sort((a, b) {
      final scoreCmp = b.summary.rawScore.compareTo(a.summary.rawScore);
      if (scoreCmp != 0) return scoreCmp;
      final delayCmp = a.summary.effectiveDelayMs.compareTo(
        b.summary.effectiveDelayMs,
      );
      if (delayCmp != 0) return delayCmp;
      return a.name.compareTo(b.name);
    });

    return Scaffold(
      title: 'Connectivity stats & regions',
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: 'Refresh',
          onPressed: () {
            ref.invalidate(connectivityStatsProvider);
          },
        ),
        if (dav != null)
          IconButtonData(
            glyph: AppGlyphs.cloudSync,
            tooltip: 'Sync WebDAV',
            onPressed: () {
              unawaited(_syncWebDav());
            },
          ),
        IconButtonData(
          glyph: AppGlyphs.delete,
          tooltip: 'Clear all',
          onPressed: () {
            unawaited(_clearStats());
          },
        ),
      ],
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: 'Custom region priority (${customOrder.length})',
            items: [
              for (var i = 0; i < customOrder.length; i++)
                ListItem(
                  title: Text(
                    '${customOrder[i]} ${regionLabelForFlag(customOrder[i])}',
                  ),
                  subtitle: Text('Priority #${i + 1}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Move up',
                        onPressed: i == 0
                            ? null
                            : () {
                                unawaited(
                                  orderNotifier
                                      .moveUp(i)
                                      .then((_) => _syncOrderToCoreIfEnabled()),
                                );
                              },
                        iconSize: 18,
                        icon: const GlyphIcon(AppGlyphs.arrowUp),
                      ),
                      IconButton(
                        tooltip: 'Move down',
                        onPressed: i == customOrder.length - 1
                            ? null
                            : () {
                                unawaited(
                                  orderNotifier
                                      .moveDown(i)
                                      .then((_) => _syncOrderToCoreIfEnabled()),
                                );
                              },
                        iconSize: 18,
                        icon: const GlyphIcon(AppGlyphs.arrowDown),
                      ),
                      if (customOrder.length > 1)
                        IconButton(
                          tooltip: 'Remove region',
                          onPressed: () {
                            unawaited(
                              orderNotifier
                                  .removeFlag(customOrder[i])
                                  .then((_) => _syncOrderToCoreIfEnabled()),
                            );
                          },
                          iconSize: 18,
                          icon: const GlyphIcon(AppGlyphs.close),
                        ),
                    ],
                  ),
                ),
              if (remainingRegions.isNotEmpty)
                ListItem<String>.options(
                  title: const Text('Add region'),
                  leading: const GlyphIcon(AppGlyphs.add),
                  options: remainingRegions,
                  value: remainingRegions.first,
                  textBuilder: (flag) => '$flag ${regionLabelForFlag(flag)}',
                  onChanged: (flag) {
                    unawaited(
                      orderNotifier
                          .addFlag(flag)
                          .then((_) => _syncOrderToCoreIfEnabled()),
                    );
                  },
                ),
              ListItem(
                title: const Text('Reset default region order'),
                leading: const GlyphIcon(AppGlyphs.reset),
                onTap: () {
                  unawaited(
                    orderNotifier.reset().then(
                      (_) => _syncOrderToCoreIfEnabled(),
                    ),
                  );
                },
              ),
            ],
          ),
          generateSection(
            title: 'Node connectivity scores (${entries.length})',
            items: [
              if (entries.isEmpty)
                const ListItem(
                  title: Text('No connectivity statistics recorded yet'),
                )
              else
                for (final item in entries)
                  Builder(
                    builder: (_) {
                      final totalWeighted =
                          item.summary.weightedSuccess +
                          item.summary.weightedFailure;
                      final ratePct = totalWeighted > 0
                          ? ((item.summary.weightedSuccess * 100) /
                                    totalWeighted)
                                .round()
                          : 0;
                      return ListItem(
                        title: EmojiText(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          'Score ${item.summary.score} · '
                          'Success $ratePct% · '
                          'Delay ${item.summary.effectiveDelayMs.round()} ms',
                        ),
                        trailing: Text(
                          '${item.entry.days.values.fold<int>(0, (s, d) => s + d.success)}/'
                          '${item.entry.days.values.fold<int>(0, (s, d) => s + d.failure)}',
                          style: AppTextStyle.footnote.of(context).toLighter,
                        ),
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
