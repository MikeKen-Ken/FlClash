import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> runProfileMergeWithBanner(WidgetRef ref) async {
  final notifier = ref.read(diyProfilesActionProvider.notifier);
  final res = await globalState.loadingRun<MergeProfileResult>(
    notifier.mergeSelectedProfiles,
    tag: LoadingTag.profiles,
    title: 'Merge subscriptions',
  );
  if (res == null) return;
  dialogs.showBanner(
    'Merged ${res.proxyCount} proxies from ${res.sourceCount} '
    'subscriptions (dropped ${res.droppedCount}).',
    level: BannerLevel.success,
  );
}

Future<void> runUpdateAllAndMergeWithBanner(WidgetRef ref) async {
  final notifier = ref.read(diyProfilesActionProvider.notifier);
  final res = await globalState.loadingRun<MergeProfileResult>(
    notifier.updateAllRemoteAndMerge,
    tag: LoadingTag.profiles,
    title: 'Update all & merge',
  );
  if (res == null) return;
  dialogs.showBanner(
    'Updated & merged ${res.proxyCount} proxies '
    '(dropped ${res.droppedCount}).',
    level: BannerLevel.success,
  );
}

Future<void> toggleProfileMergeInclusionWithBanner(
  WidgetRef ref,
  int profileId,
  bool nextIncluded,
) async {
  String? warning;
  final res = await globalState.loadingRun<MergeProfileResult?>(
    () async {
      try {
        return await ref
            .read(diyProfilesActionProvider.notifier)
            .setMergeInclusionAndMerge(profileId, nextIncluded);
      } on MessageException catch (e) {
        warning = e.message;
        return null;
      } catch (e) {
        warning = e.toString();
        return null;
      }
    },
    tag: LoadingTag.profiles,
    title: 'Merge subscriptions',
    silence: true,
  );
  if (warning != null) {
    dialogs.showBanner(warning!, level: BannerLevel.warning);
    return;
  }
  if (res != null) {
    dialogs.showBanner(
      'Merged ${res.proxyCount} proxies from ${res.sourceCount} '
      'subscriptions.',
      level: BannerLevel.success,
    );
  }
}

Future<void> remergeAfterDeleteIfNeeded(WidgetRef ref) async {
  final remaining = ref.read(profilesProvider);
  final inclusion = ref.read(mergeInclusionProvider);
  if (findMergeTargetProfile(remaining) == null ||
      selectMergeSourceProfiles(remaining, inclusion).isEmpty) {
    return;
  }
  try {
    await ref.read(diyProfilesActionProvider.notifier).mergeSelectedProfiles();
  } catch (e) {
    dialogs.showBanner(e.toString(), level: BannerLevel.warning);
  }
}

Future<void> retryProfileActivationWithBanner(
  WidgetRef ref,
  int profileId,
) async {
  final ok = await globalState.loadingRun<bool>(
    () => ref
        .read(diyProfileActivationProvider.notifier)
        .retryActivateWithoutDownload(profileId),
    tag: LoadingTag.profiles,
    title: 'Retry activation',
  );
  if (ok == true) {
    dialogs.showBanner(
      'Profile activated from cache',
      level: BannerLevel.success,
    );
  }
}

class ProfileCardSubtitle extends StatelessWidget {
  const ProfileCardSubtitle({
    super.key,
    required this.profile,
    required this.primaryLabel,
    required this.meta,
    required this.usage,
    this.activation,
  });

  final Profile profile;
  final String primaryLabel;
  final DiyProfileMeta meta;
  final double? usage;
  final ProfileActivationRecord? activation;

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyle.footnote.of(context).toLighter;
    final primaryText = Text(
      primaryLabel,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final desc = meta.description.trim();
    final host = profile.type == ProfileType.url
        ? extractProfileHost(profile.url)
        : null;
    final activationText = activation?.statusLabel();
    final secondaryLabel = activationText ?? (desc.isNotEmpty ? desc : host);
    if (secondaryLabel == null && usage == null) {
      return primaryText;
    }
    final colorScheme = context.colorScheme;
    final homeUrl = meta.homeUrl.trim();
    Widget? secondaryWidget;
    if (secondaryLabel != null) {
      final textWidget = Text(
        secondaryLabel,
        style: homeUrl.isNotEmpty
            ? style.copyWith(
                color: colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: colorScheme.primary,
              )
            : style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      secondaryWidget = Tooltip(
        message: homeUrl.isNotEmpty
            ? homeUrl
            : (desc.isNotEmpty ? desc : profile.url),
        child: homeUrl.isNotEmpty
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  unawaited(dialogs.openUrl(homeUrl));
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: textWidget,
                ),
              )
            : textWidget,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        primaryText,
        ?secondaryWidget,
        if (usage != null)
          SizedBox(
            height: 3,
            width: double.infinity,
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                ),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: usage!.clamp(0.0, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: colorScheme.primary),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ProfileCardQuickActions extends StatelessWidget {
  const ProfileCardQuickActions({
    super.key,
    required this.isUpdating,
    required this.homeUrl,
    required this.isUrl,
    required this.syncTooltip,
    required this.onSync,
    this.onRetryActivate,
  });

  final bool isUpdating;
  final String homeUrl;
  final bool isUrl;
  final String syncTooltip;
  final VoidCallback onSync;
  final VoidCallback? onRetryActivate;

  @override
  Widget build(BuildContext context) {
    if (isUpdating) {
      return const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (onRetryActivate != null)
          IconButton(
            tooltip: 'Retry activation (no download)',
            onPressed: onRetryActivate,
            iconSize: 18,
            icon: const GlyphIcon(AppGlyphs.bolt),
          ),
        if (homeUrl.isNotEmpty)
          IconButton(
            tooltip: 'Open website',
            onPressed: () {
              unawaited(dialogs.openUrl(homeUrl));
            },
            iconSize: 18,
            icon: const GlyphIcon(AppGlyphs.openExternal),
          ),
        if (isUrl)
          IconButton(
            tooltip: syncTooltip,
            onPressed: onSync,
            iconSize: 18,
            icon: const GlyphIcon(AppGlyphs.refresh),
          ),
      ],
    );
  }
}

class ProfileCardMergeCheckbox extends StatelessWidget {
  const ProfileCardMergeCheckbox({
    super.key,
    required this.included,
    required this.onChanged,
  });

  final bool included;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: included ? 'Included in merge' : 'Excluded from merge',
      child: Checkbox(value: included, onChanged: onChanged),
    );
  }
}
