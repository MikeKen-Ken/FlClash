import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/diy_profile_meta.dart';
import 'package:fl_clash/providers/diy_profiles.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'edit_meta_section.dart';

enum _ProfileField { label, url, homeUrl, timeoutSeconds, autoUpdateInterval }

class EditProfileView extends ConsumerStatefulWidget {
  final Profile profile;

  const EditProfileView({super.key, required this.profile});

  @override
  ConsumerState<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends ConsumerState<EditProfileView> {
  late final TextEditingController _labelController;
  late final TextEditingController _urlController;
  late final TextEditingController _descController;
  late final TextEditingController _homeUrlController;
  late final TextEditingController _userAgentController;
  late final TextEditingController _timeoutSecondsController;
  late final TextEditingController _ageSecretKeyController;
  late final TextEditingController _autoUpdateDurationController;
  late ProfileFetchProxyMode _proxyMode;
  late bool _acceptInvalidCerts;
  late bool _autoUpdate;
  Uint8List? _editedData;
  bool _attempted = false;
  final _fileInfoNotifier = ValueNotifier<FileInfo?>(null);
  late SetupAction _setupAction;
  Uint8List? _fileData;

  @override
  void initState() {
    super.initState();
    final meta =
        ref.read(diyProfileMetaProvider)[widget.profile.id] ??
        const DiyProfileMeta();
    _labelController = TextEditingController(text: widget.profile.label);
    _urlController = TextEditingController(text: widget.profile.url);
    _descController = TextEditingController(text: meta.description);
    _homeUrlController = TextEditingController(text: meta.homeUrl);
    _userAgentController = TextEditingController(text: meta.userAgent);
    _timeoutSecondsController = TextEditingController(
      text: meta.timeoutSeconds?.toString() ?? '',
    );
    _proxyMode = meta.proxyMode;
    _acceptInvalidCerts = meta.acceptInvalidCerts;
    _ageSecretKeyController = TextEditingController(
      text: widget.profile.ageSecretKey,
    );
    _autoUpdate = widget.profile.autoUpdate;
    _autoUpdateDurationController = TextEditingController(
      text: widget.profile.autoUpdateDuration.inMinutes.toString(),
    );
    _setupAction = ref.read(setupActionProvider.notifier);
    _updateFileInfo();
  }

  Future<void> _updateFileInfo() async {
    final file = await widget.profile.file;
    final fileInfo = await file.getFileInfo();
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = fileInfo;
  }

  ({_ProfileField field, String message})? _issue(
    AppLocalizations appLocalizations,
  ) {
    final labelError = validateProfileName(
      appLocalizations,
      _labelController.text,
    );
    if (labelError != null) {
      return (field: _ProfileField.label, message: labelError);
    }
    if (widget.profile.type != ProfileType.url) {
      return null;
    }
    final url = _urlController.text;
    if (url.isEmpty) {
      return (
        field: _ProfileField.url,
        message: appLocalizations.profileUrlNullValidationDesc,
      );
    }
    if (!url.isUrl) {
      return (
        field: _ProfileField.url,
        message: appLocalizations.profileUrlInvalidValidationDesc,
      );
    }
    final metaIssue = validateDiyProfileMetaFields(
      isUrl: true,
      homeUrlText: _homeUrlController.text,
      timeoutText: _timeoutSecondsController.text,
    );
    if (metaIssue != null) {
      return (
        field: switch (metaIssue.field) {
          DiyProfileMetaField.homeUrl => _ProfileField.homeUrl,
          DiyProfileMetaField.timeoutSeconds => _ProfileField.timeoutSeconds,
        },
        message: metaIssue.message,
      );
    }
    final globalAutoUpdate = ref.read(globalUpdateSettingsProvider).enabled;
    if (globalAutoUpdate || !_autoUpdate) {
      return null;
    }
    final interval = _autoUpdateDurationController.text;
    if (interval.isEmpty) {
      return (
        field: _ProfileField.autoUpdateInterval,
        message: appLocalizations.profileAutoUpdateIntervalNullValidationDesc,
      );
    }
    if ((int.tryParse(interval) ?? 0) <= 0) {
      return (
        field: _ProfileField.autoUpdateInterval,
        message:
            appLocalizations.profileAutoUpdateIntervalInvalidValidationDesc,
      );
    }
    return null;
  }

  void _handleChanged(String _) {
    if (_attempted) {
      setState(() {});
    }
  }

  Future<void> _handleConfirm() async {
    if (_issue(context.appLocalizations) != null) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    final current =
        ref.read(profilesProvider).getProfile(widget.profile.id) ??
        widget.profile;
    final previousMeta =
        ref.read(diyProfileMetaProvider)[widget.profile.id] ??
        const DiyProfileMeta();
    final parsedTimeout = int.tryParse(_timeoutSecondsController.text.trim());
    final nextMeta = DiyProfileMeta(
      homeUrl:
          normalizeSubscriptionHomeUrl(_homeUrlController.text) ??
          _homeUrlController.text.trim(),
      description: _descController.text.trim(),
      userAgent: _userAgentController.text.trim(),
      timeoutSeconds: parsedTimeout != null && parsedTimeout > 0
          ? parsedTimeout
          : null,
      proxyMode: _proxyMode,
      acceptInvalidCerts: _acceptInvalidCerts,
    );
    final appLocalizations = context.appLocalizations;
    unawaited(
      ref.read(diyProfileMetaProvider.notifier).setMeta(current.id, nextMeta),
    );
    final interval = int.tryParse(_autoUpdateDurationController.text);
    var profile = current.copyWith(
      url: _urlController.text,
      ageSecretKey: _ageSecretKeyController.text.trim(),
      label: _labelController.text,
      autoUpdate: _autoUpdate,
      autoUpdateDuration: interval != null && interval > 0
          ? Duration(minutes: interval)
          : current.autoUpdateDuration,
    );
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final fetchOptionsChanged =
        previousMeta.userAgent != nextMeta.userAgent ||
        previousMeta.timeoutSeconds != nextMeta.timeoutSeconds ||
        previousMeta.proxyMode != nextMeta.proxyMode ||
        previousMeta.acceptInvalidCerts != nextMeta.acceptInvalidCerts;
    final hasUpdate =
        current.url != profile.url ||
        current.ageSecretKey != profile.ageSecretKey ||
        (widget.profile.type == ProfileType.url && fetchOptionsChanged);
    if (_fileData != null) {
      if (profile.type == ProfileType.url && _autoUpdate) {
        final res = await dialogs.showMessage(
          title: appLocalizations.tip,
          message: TextSpan(text: appLocalizations.profileHasUpdate),
        );
        if (res == true) {
          profile = profile.copyWith(autoUpdate: false);
        }
      }
      final savedProfile = await globalState.safeRun(
        () => profile.saveFile(
          _fileData!,
          validate: (path, key) =>
              ref.read(coreHandlerProvider).validateProfile(path, key),
        ),
      );
      if (savedProfile == null) {
        return;
      }
      profilesAction.putProfile(savedProfile);
    } else if (!hasUpdate) {
      profilesAction.putProfile(profile);
    } else {
      unawaited(
        globalState.safeRun(() async {
          await Future.delayed(commonDuration);
          if (hasUpdate) {
            await profilesAction.updateProfile(profile);
          }
        }),
      );
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _setAutoUpdate(bool value) {
    if (_autoUpdate == value) return;
    setState(() {
      _autoUpdate = value;
    });
  }

  Future<void> _handleSaveEdit(BuildContext context, Uint8List data) async {
    final issue = await globalState.safeRun(
      () => ref
          .read(profilesActionProvider.notifier)
          .validateConfigWithData(data),
      silence: false,
    );
    if (issue != null) {
      unawaited(
        dialogs.showAlert(
          title: currentAppLocalizations.tip,
          message: TextSpan(text: issue),
        ),
      );
      return;
    }
    if (context.mounted) {
      Navigator.of(context).pop(data);
    }
  }

  Future<void> _editProfileFile() async {
    final title = widget.profile.label.takeFirstValid([
      widget.profile.id.toString(),
    ]);
    final editedData = _editedData;
    final editorPage = EditorPage(
      title: title,
      load: () async => editedData != null
          ? CodeForgeDocument.fromUtf8(editedData)
          : openEditorFile(
              await appPath.getProfilePath(widget.profile.id.toString()),
            ),
      onSave: (context, _, content) async {
        final data = await content.readBytes();
        if (context.mounted) {
          await _handleSaveEdit(context, data);
        }
      },
      onPop: (context, _, content) async {
        final res = await dialogs.showMessage(
          title: title,
          message: TextSpan(text: context.appLocalizations.hasCacheChange),
        );
        if (res != true || !context.mounted) {
          return true;
        }
        final data = await content.readBytes();
        if (context.mounted) {
          unawaited(_handleSaveEdit(context, data));
        }
        return false;
      },
    );
    final data = await pushNestedPage<Uint8List>(context, editorPage);
    if (data == null || !mounted) {
      return;
    }
    _editedData = data;
    setState(() {
      _fileData = data;
    });
    _fileInfoNotifier.value = _fileInfoNotifier.value?.copyWith(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _uploadProfileFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    if (platformFile == null) return;
    final fileData = await platformFile.readBytes();
    if (!mounted) {
      return;
    }
    setState(() {
      _fileData = fileData;
    });
    _fileInfoNotifier.value = _fileInfoNotifier.value?.copyWith(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _handleBack() async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.fileIsUpdate),
    );
    if (res == true) {
      unawaited(_handleConfirm());
    } else {
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    _descController.dispose();
    _homeUrlController.dispose();
    _userAgentController.dispose();
    _timeoutSecondsController.dispose();
    _ageSecretKeyController.dispose();
    _fileInfoNotifier.dispose();
    _autoUpdateDurationController.dispose();
    super.dispose();
    _setupAction.autoApplyProfile();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isUrl = widget.profile.type == ProfileType.url;
    final globalUpdate = ref.watch(globalUpdateSettingsProvider);
    final issue = _attempted ? _issue(appLocalizations) : null;
    final sections = [
      generateSection(
        items: [
          _ProfileNameField(
            controller: _labelController,
            invalid: issue?.field == _ProfileField.label,
            onChanged: _handleChanged,
          ),
          ProfileDescriptionField(
            controller: _descController,
            onChanged: _handleChanged,
          ),
          if (isUrl) ...[
            _ProfileUrlField(
              controller: _urlController,
              invalid: issue?.field == _ProfileField.url,
              onChanged: _handleChanged,
            ),
            ProfileHomeUrlField(
              controller: _homeUrlController,
              invalid: issue?.field == _ProfileField.homeUrl,
              onChanged: (_) => setState(() {}),
            ),
          ],
          _AgeSecretKeyField(controller: _ageSecretKeyController),
        ],
      ),
      if (isUrl)
        generateSection(
          items: [
            if (globalUpdate.enabled)
              ListItem(
                title: Text(appLocalizations.autoUpdate),
                subtitle: Text(
                  'Managed by global schedule (every ${globalUpdate.hours}h)',
                ),
              )
            else ...[
              FormRow(
                title: appLocalizations.autoUpdate,
                onPressed: () => _setAutoUpdate(!_autoUpdate),
                trailing: Switch(value: _autoUpdate, onChanged: _setAutoUpdate),
              ),
              if (_autoUpdate)
                _AutoUpdateIntervalField(
                  controller: _autoUpdateDurationController,
                  invalid: issue?.field == _ProfileField.autoUpdateInterval,
                  onChanged: _handleChanged,
                ),
            ],
          ],
        ),
      generateSection(
        items: [
          _ProfileFileItem(
            fileInfoNotifier: _fileInfoNotifier,
            onEdit: _editProfileFile,
            onUpload: _uploadProfileFile,
          ),
        ],
      ),
      if (isUrl)
        generateSection(
          title: 'Subscription fetch options',
          items: buildRemoteFetchSettingsItems(
            context: context,
            appLocalizations: appLocalizations,
            userAgentController: _userAgentController,
            timeoutSecondsController: _timeoutSecondsController,
            timeoutInvalid: issue?.field == _ProfileField.timeoutSeconds,
            onChanged: _handleChanged,
            proxyMode: _proxyMode,
            onProxyModeChanged: (mode) => setState(() {
              _proxyMode = mode;
            }),
            acceptInvalidCerts: _acceptInvalidCerts,
            onAcceptInvalidCertsChanged: (value) => setState(() {
              _acceptInvalidCerts = value;
            }),
          ),
        ),
    ];
    return FocusTraversalGroup(
      policy: PageTraversalPolicy(),
      child: PageFocusScope(
        child: PopGuard(
          onPop: _fileData == null
              ? null
              : (_) {
                  _handleBack();
                  return false;
                },
          child: Scaffold(
            title: appLocalizations.edit,
            confirmationAction: IconButtonData(
              glyph: AppGlyphs.check,
              onPressed: _handleConfirm,
              tooltip: appLocalizations.save,
            ),
            body: Builder(
              builder: (context) => ListView(
                padding: context.listInsets.page().copyWith(
                  top: context.sectionsTopPadding,
                  bottom: context.bottomInset + 16,
                ),
                children: [
                  ErrorBanner(message: issue?.message),
                  ...sections,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String? validateProfileName(AppLocalizations appLocalizations, String? value) {
  if (value == null || value.isEmpty) {
    return appLocalizations.profileNameNullValidationDesc;
  }
  return null;
}

Future<void> renameProfile(
  BuildContext context,
  WidgetRef ref,
  Profile profile, {
  bool selectAll = false,
}) async {
  final appLocalizations = context.appLocalizations;
  final profilesAction = ref.read(profilesActionProvider.notifier);
  final label = await dialogs.showCommonDialog<String>(
    child: InputDialog(
      title: appLocalizations.rename,
      labelText: appLocalizations.name,
      value: profile.label,
      selectAll: selectAll,
      inputFormatters: TextInputLimits.limit(TextInputLimits.name),
      validator: (value) => validateProfileName(appLocalizations, value),
    ),
  );
  if (label == null || label == profile.label) {
    return;
  }
  profilesAction.putProfile(profile.copyWith(label: label));
}

class _ProfileNameField extends StatelessWidget {
  const _ProfileNameField({
    required this.controller,
    required this.invalid,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool invalid;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return FormRow(
      title: appLocalizations.name,
      invalid: invalid,
      trailing: FormRowTextField(
        controller: controller,
        hintText: appLocalizations.required,
        textInputAction: TextInputAction.next,
        inputFormatters: TextInputLimits.limit(TextInputLimits.name),
        onChanged: onChanged,
      ),
    );
  }
}

class _ProfileUrlField extends StatelessWidget {
  const _ProfileUrlField({
    required this.controller,
    required this.invalid,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool invalid;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return FormRow(
      title: appLocalizations.url,
      invalid: invalid,
      trailing: FormRowTextField(
        controller: controller,
        hintText: appLocalizations.required,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        inputFormatters: TextInputLimits.limit(TextInputLimits.url),
        onChanged: onChanged,
      ),
    );
  }
}

class _AgeSecretKeyField extends StatelessWidget {
  const _AgeSecretKeyField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return FormRow(
      title: appLocalizations.ageSecretKey,
      trailing: FormRowSecretTextField(
        controller: controller,
        hintText: appLocalizations.optional,
        textInputAction: TextInputAction.next,
      ),
    );
  }
}

class _AutoUpdateIntervalField extends StatelessWidget {
  const _AutoUpdateIntervalField({
    required this.controller,
    required this.invalid,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool invalid;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return FormRow(
      title: appLocalizations.autoUpdateInterval,
      invalid: invalid,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: FormRowTextField(
              controller: controller,
              hintText: appLocalizations.required,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: TextInputLimits.digitsOnly(
                TextInputLimits.interval,
              ),
              onChanged: onChanged,
            ),
          ),
          Text(
            appLocalizations.minutes,
            style: AppTextStyle.subheadline.of(context),
          ),
        ],
      ),
    );
  }
}

class _ProfileFileItem extends StatelessWidget {
  const _ProfileFileItem({
    required this.fileInfoNotifier,
    required this.onEdit,
    required this.onUpload,
  });

  final ValueNotifier<FileInfo?> fileInfoNotifier;
  final VoidCallback onEdit;
  final VoidCallback onUpload;

  Widget _buildSubtitle(BuildContext context, FileInfo fileInfo) {
    final style = context.listCaptionStyle;
    final lastModified = fileInfo.lastModified;
    if (lastModified == null) {
      return Text(context.appLocalizations.unknown, style: style);
    }
    return LastUpdateTimeText(lastUpdateDate: lastModified, style: style);
  }

  List<PopupMenuItem> _menuItems(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return [
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: onEdit,
      ),
      PopupMenuItem(
        glyph: AppGlyphs.upload,
        label: appLocalizations.upload,
        onPressed: onUpload,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ValueListenableBuilder<FileInfo?>(
      valueListenable: fileInfoNotifier,
      builder: (context, fileInfo, _) {
        return FadeThroughBox(
          alignment: Alignment.centerLeft,
          child: fileInfo == null
              ? Container()
              : ContextMenuRegion(
                  menuItems: _menuItems(context),
                  child: DecorationListItem(
                    contentPadding: EdgeInsetsDirectional.only(
                      start: context.listInsets.leading,
                    ),
                    title: Text(appLocalizations.profile),
                    subtitle: _buildSubtitle(context, fileInfo),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          fileInfo.size.traffic.show,
                          style: context.listCaptionStyle,
                        ),
                        const DisclosureIndicator(),
                      ],
                    ),
                    onPressed: onEdit,
                  ),
                ),
        );
      },
    );
  }
}
