import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/edit_meta_section.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const defaultLocalProfileTemplateYaml = '''mixed-port: 7890
allow-lan: false
mode: rule
log-level: info
proxies: []
proxy-groups:
  - name: 🚀 节点选择
    type: select
    proxies:
      - DIRECT
rules:
  - MATCH,🚀 节点选择
''';

abstract final class LocalTemplateProfileFactory {
  static Future<Profile?> createAndActivate(WidgetRef ref) async {
    final core = ref.read(coreHandlerProvider);
    final bytes = Uint8List.fromList(
      utf8.encode(defaultLocalProfileTemplateYaml),
    );
    final created = await globalState.loadingRun<Profile>(
      () => Profile.normal(label: 'Local').saveFile(
        bytes,
        validate: (path, key) => core.validateProfile(path, key),
      ),
      tag: null,
      title: 'New local template',
    );
    if (created == null) return null;
    final profilesNotifier = ref.read(profilesProvider.notifier);
    final existing = ref.read(profilesProvider);
    final hasNonBackupLocal = findMergeTargetProfile(existing) != null;
    if (hasNonBackupLocal) {
      profilesNotifier.put(created);
    } else {
      profilesNotifier.reorder([created, ...existing]);
      ref.read(currentProfileIdProvider.notifier).value = created.id;
    }
    return created;
  }
}

enum _CreateRemoteField { url, homeUrl }

class CreateRemoteProfileSheet extends ConsumerStatefulWidget {
  const CreateRemoteProfileSheet({super.key});

  @override
  ConsumerState<CreateRemoteProfileSheet> createState() =>
      _CreateRemoteProfileSheetState();
}

class _CreateRemoteProfileSheetState
    extends ConsumerState<CreateRemoteProfileSheet> {
  final _labelController = TextEditingController();
  final _descController = TextEditingController();
  final _urlController = TextEditingController();
  final _homeUrlController = TextEditingController();
  var _attempted = false;

  @override
  void dispose() {
    _labelController.dispose();
    _descController.dispose();
    _urlController.dispose();
    _homeUrlController.dispose();
    super.dispose();
  }

  ({_CreateRemoteField field, String message})? _issue() {
    final appLocalizations = context.appLocalizations;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      return (
        field: _CreateRemoteField.url,
        message: appLocalizations.emptyTip(appLocalizations.link),
      );
    }
    if (!url.isUrl && !url.isShareLink) {
      return (
        field: _CreateRemoteField.url,
        message: appLocalizations.invalidLinkTip,
      );
    }
    final metaIssue = validateDiyProfileMetaFields(
      isUrl: true,
      homeUrlText: _homeUrlController.text,
      timeoutText: '',
    );
    if (metaIssue != null) {
      return (field: _CreateRemoteField.homeUrl, message: metaIssue.message);
    }
    return null;
  }

  void _onChanged(String _) {
    if (_attempted) {
      setState(() {});
    }
  }

  Future<void> _submit() async {
    if (_issue() != null) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    final link = _urlController.text.trim();
    final label = _labelController.text.trim();
    final description = _descController.text.trim();
    final homeUrl = normalizeSubscriptionHomeUrl(_homeUrlController.text) ?? '';
    final beforeIds = {for (final item in ref.read(profilesProvider)) item.id};
    Navigator.of(context).pop();
    await ref
        .read(profilesActionProvider.notifier)
        .addProfileFromLink(link, label: label.isEmpty ? null : label);
    if (description.isEmpty && homeUrl.isEmpty) {
      return;
    }
    final created = ref
        .read(profilesProvider)
        .where((item) => !beforeIds.contains(item.id) && item.url == link)
        .firstOrNull;
    if (created != null) {
      final metaNotifier = ref.read(diyProfileMetaProvider.notifier);
      final currentMeta = metaNotifier.metaFor(created.id);
      await metaNotifier.setMeta(
        created.id,
        currentMeta.copyWith(
          description: description.isNotEmpty
              ? description
              : currentMeta.description,
          homeUrl: homeUrl.isNotEmpty ? homeUrl : currentMeta.homeUrl,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final issue = _attempted ? _issue() : null;
    return FormPage(
      title: 'New remote subscription',
      error: issue?.message,
      onSave: _submit,
      children: [
        generateSection(
          items: [
            FormRow(
              title: appLocalizations.name,
              trailing: FormRowTextField(
                controller: _labelController,
                hintText: appLocalizations.optional,
                textInputAction: TextInputAction.next,
                inputFormatters: TextInputLimits.limit(TextInputLimits.name),
                onChanged: _onChanged,
              ),
            ),
            ProfileDescriptionField(
              controller: _descController,
              onChanged: _onChanged,
            ),
            FormRow(
              title: appLocalizations.link,
              invalid: issue?.field == _CreateRemoteField.url,
              trailing: FormRowTextField(
                controller: _urlController,
                hintText: appLocalizations.required,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(TextInputLimits.url),
                onChanged: _onChanged,
              ),
            ),
            ProfileHomeUrlField(
              controller: _homeUrlController,
              invalid: issue?.field == _CreateRemoteField.homeUrl,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> showCreateRemoteProfileSheet(BuildContext context) {
  return showFormSheet<void>(
    context: context,
    builder: (_) => const CreateRemoteProfileSheet(),
  );
}
