import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RuntimeYamlQuickMenu extends ConsumerWidget {
  const RuntimeYamlQuickMenu({super.key, required this.builder});

  final Widget Function(PopupOpen open) builder;

  Future<void> _uploadRuntimeYaml(WidgetRef ref) async {
    const warning =
        'Runtime YAML may contain sensitive server credentials. '
        'Upload to WebDAV?';
    final confirmed = await dialogs.showMessage(
      title: 'Upload runtime YAML',
      message: const TextSpan(text: warning),
    );
    if (confirmed != true) return;
    final syncNotifier = ref.read(diySyncActionProvider.notifier);
    final res = await globalState.loadingRun<bool>(
      () async {
        await syncNotifier.uploadRuntimeYamlNow();
        return true;
      },
      tag: LoadingTag.profiles,
      title: 'Upload runtime YAML',
    );
    if (res == true) {
      dialogs.showBanner(
        'Runtime YAML uploaded to WebDAV.',
        level: BannerLevel.success,
      );
    }
  }

  Future<void> _downloadRuntimeYaml(WidgetRef ref) async {
    final syncNotifier = ref.read(diySyncActionProvider.notifier);
    final res = await globalState.loadingRun<bool>(
      () async {
        await syncNotifier.downloadRuntimeYamlNow();
        return true;
      },
      tag: LoadingTag.profiles,
      title: 'Download runtime YAML',
    );
    if (res == true) {
      dialogs.showBanner(
        'Runtime YAML downloaded and activated.',
        level: BannerLevel.success,
      );
    }
  }

  Future<void> _shareRuntimeYamlLan(WidgetRef ref) async {
    final currentId = ref.read(currentProfileIdProvider);
    if (currentId == null) {
      dialogs.showBanner(
        'No active profile selected',
        level: BannerLevel.warning,
      );
      return;
    }
    final server = RuntimeLanShareServer();
    try {
      final setupAction = ref.read(setupActionProvider.notifier);
      final yamlText = await setupAction.getProfileWithId(currentId);
      if (yamlText.trim().isEmpty) return;
      final session = await server.start(yamlText);
      await dialogs.showQrCode(
        title: 'LAN Share (600s)',
        data: session.primaryUrl,
        message: session.urls.join('\n'),
      );
    } finally {
      await server.stop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dav = ref.watch(davSettingProvider);
    final runtimeInterval = ref.watch(runtimeYamlAutoIntervalProvider);
    return PopupAnchor(
      targetBuilder: builder,
      popupBuilder: (_) => PopupMenu(
        items: [
          if (dav != null) ...[
            PopupMenuItem(
              glyph: AppGlyphs.upload,
              label: 'Upload runtime YAML',
              onPressed: () {
                unawaited(_uploadRuntimeYaml(ref));
              },
            ),
            PopupMenuItem(
              glyph: AppGlyphs.cloudDownload,
              label: 'Download runtime YAML',
              onPressed: () {
                unawaited(_downloadRuntimeYaml(ref));
              },
            ),
            PopupMenuItem(
              glyph: AppGlyphs.clock,
              label: 'Runtime YAML auto-download',
              subItems: [
                for (final interval in RuntimeYamlAutoDownloadInterval.values)
                  PopupMenuItem(
                    label: interval.label,
                    checked: runtimeInterval == interval,
                    onPressed: () {
                      unawaited(
                        ref
                            .read(runtimeYamlAutoIntervalProvider.notifier)
                            .setInterval(interval),
                      );
                    },
                  ),
              ],
            ),
          ] else
            PopupMenuItem(
              glyph: AppGlyphs.info,
              label: 'WebDAV not configured',
              onPressed: () {
                dialogs.showBanner(
                  'Configure WebDAV in Backup & Restore to sync runtime YAML.',
                  level: BannerLevel.info,
                );
              },
            ),
          PopupMenuItem(
            section: const PopupMenuSection(),
            glyph: AppGlyphs.qrCode,
            label: 'Share runtime YAML via LAN QR',
            onPressed: () {
              unawaited(_shareRuntimeYamlLan(ref));
            },
          ),
        ],
      ),
    );
  }
}
