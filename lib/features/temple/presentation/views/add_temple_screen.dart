import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/error/failure_text.dart';
import '../../../../core/feedback/app_messenger.dart';
import '../../../../core/feedback/dialogs.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_page.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/decor.dart';
import '../../../../core/widgets/selection.dart';
import '../../../../core/widgets/tiles.dart';
import '../temple_labels.dart';
import '../view_models/add_temple_view_model.dart';

/// Registers another temple, run by whoever adds it. Its logo, colour and
/// team are set afterwards, in Temple settings and Temple team.
class AddTempleScreen extends ConsumerWidget {
  const AddTempleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final l10n = context.l10n;
    final state = ref.watch(addTempleViewModelProvider);
    final viewModel = ref.read(addTempleViewModelProvider.notifier);

    Future<void> submit() async {
      final added = await viewModel.submit();
      if (added == null || !context.mounted) return;
      ref.toast(l10n.toastTempleAdded(added.nameEn));
      context.go(AppRoutes.home);
    }

    Future<void> chooseTimeZone() async {
      final chosen = await showAppSheet<String>(
        context: context,
        title: l10n.addTempleTimeZoneQuestion,
        builder: (_) =>
            _TimeZoneChoices(zones: state.timeZones, selected: state.timeZone),
      );
      if (chosen != null) viewModel.setTimeZone(chosen);
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: AppPage(
          backLabel: l10n.templesTitle,
          // The picker, which sends on to Home anyone already in a temple.
          onBack: () => context.popOrGo(AppRoutes.temples),
          bottom: PrimaryButton(
            label: l10n.addTempleCta,
            onPressed: submit,
            busy: state.submitting,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScreenHeading(
                title: l10n.templesAdd,
                subtitle: l10n.addTempleIntro,
              ),
              const SizedBox(height: 16),
              AppTextField(
                label: l10n.templeFieldNameEn,
                value: state.name,
                onChanged: viewModel.setName,
                fontSize: 17,
                textCapitalization: TextCapitalization.words,
                errorText: state.nameIssue == null
                    ? null
                    : validationText(l10n, state.nameIssue!),
              ),
              const SizedBox(height: 16),
              AppTextField(
                label: l10n.templeFieldTradition,
                value: state.description,
                onChanged: viewModel.setDescription,
                fontSize: 17,
              ),
              const SizedBox(height: 16),
              Text(l10n.addTempleTimeZone, style: type.sectionTitle),
              const SizedBox(height: 6),
              Text(
                l10n.addTempleTimeZoneHelp,
                style: type.sans(15, color: colors.inkMuted, height: 1.5),
              ),
              const SizedBox(height: 10),
              GroupedCard(
                children: [
                  ListRow(
                    title: timeZoneCity(state.timeZone),
                    subtitle: state.timeZone,
                    showChevron: true,
                    onTap: chooseTimeZone,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimeZoneChoices extends StatelessWidget {
  const _TimeZoneChoices({required this.zones, required this.selected});

  final List<String> zones;
  final String selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final zone in zones) ...[
          OptionTile(
            title: timeZoneCity(zone),
            subtitle: zone,
            selected: zone == selected,
            onTap: () => Navigator.of(context).pop(zone),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
