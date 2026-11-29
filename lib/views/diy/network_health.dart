import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/diy_models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NetworkHealthView extends ConsumerStatefulWidget {
  const NetworkHealthView({super.key});

  @override
  ConsumerState<NetworkHealthView> createState() => _NetworkHealthViewState();
}

class _NetworkHealthViewState extends ConsumerState<NetworkHealthView> {
  NetworkRecoveryReport _status = const NetworkRecoveryReport();
  NetworkRecoveryMetrics? _metrics;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
    });
    try {
      final core = ref.read(coreHandlerProvider);
      final statusFuture = core.getNetworkStatus();
      final metricsFuture = core.getNetworkDiagnostics();
      final status = await statusFuture;
      final metrics = await metricsFuture;
      if (!mounted) return;
      setState(() {
        _status = status;
        _metrics = metrics;
      });
    } catch (_) {
      // Keep previous snapshot when core is unavailable.
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _triggerRecovery(String kind) async {
    final core = ref.read(coreHandlerProvider);
    try {
      await core.recoverNetwork(kind: kind, reason: 'manual-ui');
      await _refresh();
    } catch (_) {
      dialogs.showBanner('Network recovery failed', level: BannerLevel.error);
    }
  }

  void _copySanitized() {
    var metrics = _metrics;
    if (metrics == null) {
      final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      metrics = NetworkRecoveryMetrics(observedAt: epoch);
    }
    final jsonText = encodeSanitizedNetworkHealthJson(
      status: _status,
      metrics: metrics,
    );
    unawaited(dialogs.copy(jsonText));
  }

  @override
  Widget build(BuildContext context) {
    final metrics = _metrics;
    final lastTraffic = metrics?.lastTrafficAt?.toLocal().toString() ?? 'N/A';
    final observed = metrics?.observedAt.toLocal().toString() ?? 'N/A';
    final actionText = _status.action.isEmpty ? 'idle' : _status.action;
    final kindText = _status.kind.isEmpty ? 'none' : _status.kind;
    return Scaffold(
      title: 'Network health',
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          onPressed: () {
            unawaited(_refresh());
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
            title: 'Status',
            items: [
              ListItem(
                title: const Text('Last action'),
                subtitle: Text('$actionText ($kindText)'),
              ),
              ListItem(
                title: const Text('Reset adapters'),
                subtitle: Text('${_status.resetAdapters}'),
              ),
              ListItem(
                title: const Text('Restart recommended'),
                subtitle: Text('${_status.restartRecommended}'),
              ),
            ],
          ),
          generateSection(
            title: 'Diagnostics',
            items: [
              ListItem(
                title: const Text('Observed at'),
                subtitle: Text(observed),
              ),
              ListItem(
                title: const Text('Last app traffic'),
                subtitle: Text(lastTraffic),
              ),
              ListItem(
                title: const Text('Counters'),
                subtitle: Text(
                  'Vetoes: ${metrics?.trafficVetoes ?? 0}, '
                  'Failed: ${metrics?.failedSearches ?? 0}, '
                  'Switches: ${metrics?.switches ?? 0}',
                ),
              ),
              ListItem(
                title: const Text('Copy sanitized diagnostics'),
                subtitle: const Text(
                  'Excludes proxies, domains, URLs and error text',
                ),
                onTap: _copySanitized,
              ),
            ],
          ),
          generateSection(
            title: 'Manual recovery',
            items: [
              ListItem(
                title: const Text('Recover DNS changed'),
                onTap: () {
                  unawaited(_triggerRecovery('dns-changed'));
                },
              ),
              ListItem(
                title: const Text('Recover DNS failure'),
                onTap: () {
                  unawaited(_triggerRecovery('dns-failure'));
                },
              ),
              ListItem(
                title: const Text('Recover route changed'),
                onTap: () {
                  unawaited(_triggerRecovery('route-changed'));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
