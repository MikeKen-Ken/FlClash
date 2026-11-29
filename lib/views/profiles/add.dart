import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/create_profile_sheet.dart';
import 'package:fl_clash/views/profiles/runtime_yaml_menu.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The ways to add a profile, in a menu out of the control [builder] makes.
class AddProfileMenu extends ConsumerWidget {
  const AddProfileMenu({super.key, required this.builder});

  final Widget Function(PopupOpen open) builder;

  Future<void> _handleAddProfileFormFile(WidgetRef ref) async {
    unawaited(ref.read(profilesActionProvider.notifier).addProfileFormFile());
  }

  Future<void> _toScan(BuildContext context, WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    if (system.isDesktop) {
      unawaited(profilesAction.addProfileFormQrCode());
      return;
    }
    final url = await BaseNavigator.push(context, const ScanPage());
    if (url == null) {
      return;
    }
    if (context.mounted) {
      await whenRouteUncovered(context);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(profilesAction.addProfileFromLink(url));
    });
  }

  Future<void> _toAdd(BuildContext context, WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final appLocalizations = context.appLocalizations;
    final res = await showNamedUrlsForm(
      context,
      title: appLocalizations.importFromLink,
      urlLabel: appLocalizations.link,
      batchTip: appLocalizations.batchLinkInputTip,
      urlValidator: (value) {
        if (value == null || value.isEmpty) {
          return appLocalizations.emptyTip(appLocalizations.link);
        }
        if (!value.isUrl && !value.isShareLink) {
          return appLocalizations.invalidLinkTip;
        }
        return null;
      },
      existingUrls: {
        for (final profile in ref.read(profilesProvider))
          if (profile.url.isNotEmpty) profile.url,
      },
      withAgeSecretKey: false,
    );
    switch (res) {
      case null:
        return;
      case [final single]:
        unawaited(
          profilesAction.addProfileFromLink(
            single.url,
            label: single.label,
            ageSecretKey: single.ageSecretKey,
          ),
        );
      default:
        unawaited(
          profilesAction.addProfilesFromLinks([
            for (final item in res) item.url,
          ]),
        );
    }
  }

  Future<void> _mergeProfiles(WidgetRef ref) async {
    final notifier = ref.read(diyProfilesActionProvider.notifier);
    final res = await globalState.loadingRun<MergeProfileResult>(
      notifier.mergeSelectedProfiles,
      tag: LoadingTag.profiles,
      title: 'Merge subscriptions',
    );
    if (res == null) return;
    final msg =
        'Merged ${res.proxyCount} proxies from ${res.sourceCount} '
        'subscriptions (dropped ${res.droppedCount}).';
    unawaited(
      dialogs.showAlert(
        title: 'Merge subscriptions',
        message: TextSpan(text: msg),
      ),
    );
  }

  Future<void> _updateAllAndMerge(WidgetRef ref) async {
    final notifier = ref.read(diyProfilesActionProvider.notifier);
    final res = await globalState.loadingRun<MergeProfileResult>(
      notifier.updateAllRemoteAndMerge,
      tag: LoadingTag.profiles,
      title: 'Update all & merge',
    );
    if (res == null) return;
    final msg =
        'Updated & merged ${res.proxyCount} proxies '
        '(dropped ${res.droppedCount}).';
    unawaited(
      dialogs.showAlert(
        title: 'Update all & merge',
        message: TextSpan(text: msg),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final hasProfiles = ref.watch(profilesProvider).isNotEmpty;
    final globalUpdate = ref.watch(globalUpdateSettingsProvider);
    final globalNotifier = ref.read(globalUpdateSettingsProvider.notifier);
    return PopupAnchor(
      targetBuilder: builder,
      popupBuilder: (_) => PopupMenu(
        items: [
          PopupMenuItem(
            glyph: AppGlyphs.qrCode,
            label: appLocalizations.qrcode,
            onPressed: () => _toScan(context, ref),
          ),
          PopupMenuItem(
            glyph: AppGlyphs.importFile,
            label: appLocalizations.file,
            onPressed: () => _handleAddProfileFormFile(ref),
          ),
          PopupMenuItem(
            glyph: AppGlyphs.cloudDownload,
            label: appLocalizations.link,
            onPressed: () => _toAdd(context, ref),
          ),
          PopupMenuItem(
            glyph: AppGlyphs.openExternal,
            label: 'New remote with website',
            onPressed: () {
              unawaited(showCreateRemoteProfileSheet(context));
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.compose,
            label: 'New local template',
            onPressed: () {
              unawaited(LocalTemplateProfileFactory.createAndActivate(ref));
            },
          ),
          if (hasProfiles) ...[
            PopupMenuItem(
              section: const PopupMenuSection(),
              glyph: AppGlyphs.puzzle,
              label: 'Merge subscriptions',
              onPressed: () {
                unawaited(_mergeProfiles(ref));
              },
            ),
            PopupMenuItem(
              glyph: AppGlyphs.sync,
              label: 'Update all & merge',
              onPressed: () {
                unawaited(_updateAllAndMerge(ref));
              },
            ),
            PopupMenuItem(
              glyph: AppGlyphs.clock,
              label: 'Global auto-update',
              checked: globalUpdate.enabled,
              onPressed: () {
                final nextEnabled = !globalUpdate.enabled;
                unawaited(globalNotifier.setSettings(enabled: nextEnabled));
              },
            ),
            PopupMenuItem(
              glyph: AppGlyphs.sliders,
              label: 'Global update interval',
              subItems: [
                for (final hours in globalUpdateIntervalOptions)
                  PopupMenuItem(
                    label: '${hours}h',
                    checked: globalUpdate.hours == hours,
                    onPressed: () {
                      unawaited(globalNotifier.setSettings(hours: hours));
                    },
                  ),
              ],
            ),
            PopupMenuItem(
              glyph: AppGlyphs.cloudSync,
              label: 'Runtime YAML & LAN Share',
              subItems: RuntimeYamlMenu.subItems(ref),
            ),
          ],
        ],
      ),
    );
  }
}
