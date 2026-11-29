import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum DiyProfileMetaField { homeUrl, timeoutSeconds }

({DiyProfileMetaField field, String message})? validateDiyProfileMetaFields({
  required bool isUrl,
  required String homeUrlText,
  required String timeoutText,
}) {
  if (!isUrl) {
    return null;
  }
  final home = homeUrlText.trim();
  if (home.isNotEmpty && normalizeSubscriptionHomeUrl(home) == null) {
    return (
      field: DiyProfileMetaField.homeUrl,
      message: 'Dashboard URL must start with http:// or https://',
    );
  }
  final timeout = timeoutText.trim();
  if (timeout.isNotEmpty && ((int.tryParse(timeout) ?? 0) <= 0)) {
    return (
      field: DiyProfileMetaField.timeoutSeconds,
      message: 'HTTP timeout must be a positive integer (seconds)',
    );
  }
  return null;
}

class ProfileDescriptionField extends StatelessWidget {
  const ProfileDescriptionField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return FormRow(
      title: 'Description',
      trailing: FormRowTextField(
        controller: controller,
        hintText: context.appLocalizations.optional,
        textInputAction: TextInputAction.next,
        onChanged: onChanged,
      ),
    );
  }
}

class ProfileHomeUrlField extends StatelessWidget {
  const ProfileHomeUrlField({
    super.key,
    required this.controller,
    required this.invalid,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool invalid;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final normalized = normalizeSubscriptionHomeUrl(controller.text);
    return FormRow(
      title: 'Dashboard URL',
      invalid: invalid,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: FormRowTextField(
              controller: controller,
              hintText: 'https://',
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              inputFormatters: TextInputLimits.limit(TextInputLimits.url),
              onChanged: onChanged,
            ),
          ),
          if (normalized != null)
            IconButton(
              tooltip: 'Open website',
              onPressed: () {
                unawaited(dialogs.openUrl(normalized));
              },
              iconSize: 18,
              icon: const GlyphIcon(AppGlyphs.openExternal),
            ),
        ],
      ),
    );
  }
}

List<Widget> buildRemoteFetchSettingsItems({
  required BuildContext context,
  required AppLocalizations appLocalizations,
  required TextEditingController userAgentController,
  required TextEditingController timeoutSecondsController,
  required bool timeoutInvalid,
  required ValueChanged<String> onChanged,
  required ProfileFetchProxyMode proxyMode,
  required ValueChanged<ProfileFetchProxyMode> onProxyModeChanged,
  required bool acceptInvalidCerts,
  required ValueChanged<bool> onAcceptInvalidCertsChanged,
}) {
  return [
    FormRow(
      title: 'User-Agent',
      trailing: FormRowTextField(
        controller: userAgentController,
        hintText: appLocalizations.optional,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        onChanged: onChanged,
      ),
    ),
    FormRow(
      title: 'HTTP timeout',
      invalid: timeoutInvalid,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: FormRowTextField(
              controller: timeoutSecondsController,
              hintText: '60',
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: onChanged,
            ),
          ),
          Text('s', style: AppTextStyle.subheadline.of(context)),
        ],
      ),
    ),
    ListItem<ProfileFetchProxyMode>.options(
      title: const Text('Update proxy'),
      subtitle: Text(proxyMode.label),
      options: ProfileFetchProxyMode.values,
      value: proxyMode,
      textBuilder: (mode) => mode.label,
      onChanged: onProxyModeChanged,
    ),
    ListItem.checkbox(
      title: const Text('Accept invalid certs'),
      value: acceptInvalidCerts,
      onChanged: (value) => onAcceptInvalidCertsChanged(value == true),
    ),
  ];
}
