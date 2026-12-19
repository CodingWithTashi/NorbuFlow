import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/feedback/app_messenger.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/decor.dart';
import '../view_models/temple_session.dart';

/// "Add a temple". Whoever already runs a temple may add another; for
/// everyone else it is shown locked, and tapping it says why.
class AddTempleTile extends ConsumerWidget {
  const AddTempleTile({super.key, required this.onAdd, this.radius = 20});

  /// Opens the Add a temple screen.
  final VoidCallback onAdd;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final l10n = context.l10n;
    final open = ref.watch(canAddTempleProvider);
    final ink = open ? colors.ink : colors.inkMuted;

    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: colors.line, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open ? onAdd : () => ref.toast(l10n.templesAddLockedBody),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              spacing: 14,
              children: [
                IconChip(
                  size: 48,
                  child: AppIcon(
                    open ? AppIcons.plus : AppIcons.lock,
                    size: 24,
                    color: open ? colors.accentText : colors.inkMuted,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.templesAdd,
                        style: type.sans(
                          17,
                          weight: FontWeight.w600,
                          color: ink,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        open ? l10n.templesAddBody : l10n.templesAddLockedBody,
                        style: type.sans(
                          14,
                          color: colors.inkMuted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                if (open)
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 20,
                    color: colors.inkMuted,
                  )
                else
                  StatusPill(
                    label: l10n.templesAddLocked,
                    icon: AppIcons.lock,
                    tone: PillTone.neutral,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
