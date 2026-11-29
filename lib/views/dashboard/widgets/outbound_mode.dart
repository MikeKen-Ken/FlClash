import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import 'card.dart';

Glyph _glyphOf(Mode mode) => switch (mode) {
  Mode.rule => AppGlyphs.rules,
  Mode.global => AppGlyphs.proxies,
  Mode.direct => AppGlyphs.target,
};

typedef _OutboundOption = ({
  String label,
  Glyph glyph,
  bool selected,
  VoidCallback onTap,
});

List<_OutboundOption> _buildOutboundOptions(
  WidgetRef ref, {
  required Mode mode,
  required bool offlineMode,
}) {
  return [
    for (final item in Mode.values)
      (
        label: item.label,
        glyph: _glyphOf(item),
        selected: !offlineMode && item == mode,
        onTap: () {
          DiyMonitorGuard.markModeChanged();
          if (offlineMode) {
            unawaited(
              ref.read(diySessionProvider.notifier).setOfflineMode(false),
            );
          }
          _changeMode(ref, item);
        },
      ),
    (
      label: 'Offline',
      glyph: AppGlyphs.wifiOff,
      selected: offlineMode,
      onTap: () {
        DiyMonitorGuard.markModeChanged();
        unawaited(
          ref.read(diySessionProvider.notifier).setOfflineMode(!offlineMode),
        );
      },
    ),
  ];
}

void _changeMode(WidgetRef ref, Mode mode) {
  if (ref.read(patchClashConfigProvider).mode == mode) return;
  ref.read(setupActionProvider.notifier).changeMode(mode);
}

class OutboundModeCard extends ConsumerWidget {
  const OutboundModeCard({super.key});

  static const _outer = 26.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final offlineMode = ref.watch(
      diySessionProvider.select((state) => state.offlineMode),
    );
    final options = _buildOutboundOptions(
      ref,
      mode: mode,
      offlineMode: offlineMode,
    );
    final tone = DashboardColors.of(context).tone;
    final style = AppTextStyle.footnote.of(context, emphasized: true);
    return DashboardCard(
      semanticLabel: context.appLocalizations.outboundMode,
      child: Column(
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.split,
            title: context.appLocalizations.outbound,
          ),
          const SizedBox(height: 12),
          ConnectedButtonGroup(
            children: [
              for (final (index, option) in options.indexed)
                Expanded(
                  child: ConnectedButton(
                    selected: option.selected,
                    first: index == 0,
                    last: index == options.length - 1,
                    outer: _outer,
                    inner: 12,
                    background: tone,
                    semanticLabel: option.label,
                    onTap: option.onTap,
                    builder: (foreground) => SizedBox(
                      height: 52,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 2,
                        children: [
                          GlyphIcon(option.glyph, size: 18, color: foreground),
                          Text(
                            option.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.copyWith(color: foreground),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The desktop control row's mode switch; its buttons sit as far in from the
/// card's ends as from its edges so their corners stay concentric.
class OutboundModeBar extends ConsumerWidget {
  const OutboundModeBar({super.key});

  static const _inset = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final offlineMode = ref.watch(
      diySessionProvider.select((state) => state.offlineMode),
    );
    final options = _buildOutboundOptions(
      ref,
      mode: mode,
      offlineMode: offlineMode,
    );
    final appLocalizations = context.appLocalizations;
    final outer = dashboardCardRadius(density) - _inset;
    final style = AppTextStyle.subheadline.of(context, emphasized: true);
    return DashboardCard(
      semanticLabel: appLocalizations.outboundMode,
      padding: EdgeInsetsDirectional.fromSTEB(
        dashboardCardPadding(density).left,
        _inset,
        _inset,
        _inset,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          spacing: 16,
          children: [
            GlyphIcon(
              AppGlyphs.split,
              size: 18,
              color: context.colorScheme.onSurfaceVariant,
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 4),
              child: Text(
                appLocalizations.outbound,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DashboardText.cardTitle(context),
              ),
            ),
            Expanded(
              child: ConnectedButtonGroup(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, option) in options.indexed)
                    Expanded(
                      child: ConnectedButton(
                        selected: option.selected,
                        first: index == 0,
                        last: index == options.length - 1,
                        outer: outer,
                        inner: 10,
                        background: DashboardColors.of(context).tone,
                        semanticLabel: option.label,
                        onTap: option.onTap,
                        builder: (foreground) => Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 6,
                          children: [
                            GlyphIcon(
                              option.glyph,
                              size: 18,
                              color: foreground,
                            ),
                            Flexible(
                              child: Text(
                                option.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.copyWith(color: foreground),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
