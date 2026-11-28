import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class ProxyRegionBar extends StatelessWidget {
  final List<String> flags;
  final String? selectedFlag;
  final ValueChanged<String?> onSelected;

  const ProxyRegionBar({
    super.key,
    required this.flags,
    required this.selectedFlag,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (flags.length < 2) {
      return const SizedBox.shrink();
    }
    final effectiveSelected =
        selectedFlag != null && flags.contains(selectedFlag)
        ? selectedFlag
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          spacing: 8,
          children: [
            Chip(
              label: context.appLocalizations.connectionsAll,
              selected: effectiveSelected == null,
              onPressed: () => onSelected(null),
            ),
            for (final flag in flags)
              Chip(
                label: '$flag ${regionLabelForFlag(flag)}',
                selected: effectiveSelected == flag,
                onPressed: () =>
                    onSelected(effectiveSelected == flag ? null : flag),
              ),
          ],
        ),
      ),
    );
  }
}
