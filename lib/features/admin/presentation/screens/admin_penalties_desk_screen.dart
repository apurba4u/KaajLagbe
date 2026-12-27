import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../dispute/domain/penalty.dart';
import '../../../dispute/presentation/penalty_providers.dart';

/// Admin Web Penalties & Appeals Desk:
/// Lists active/lifted penalties, allows lifting penalties with a reason,
/// and reviewing user penalty appeals.
class AdminPenaltiesDeskScreen extends ConsumerWidget {
  final bool showAppBar;

  const AdminPenaltiesDeskScreen({
    super.key,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final penaltiesAsync = ref.watch(adminPenaltiesProvider);

    final body = penaltiesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(err.toString(), style: AppTextStyles.bodyMedium),
        ),
      ),
      data: (penalties) {
        if (penalties.isEmpty) {
          return Center(
            child: Text(
              l10n.adminPenaltiesDeskTitle,
              style: AppTextStyles.bodyLarge.copyWith(color: AppColors.textMuted),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: penalties.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            return _AdminPenaltyCard(penalty: penalties[index]);
          },
        );
      },
    );

    if (!showAppBar) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: body,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(l10n.adminPenaltiesDeskTitle),
        backgroundColor: AppColors.surface,
      ),
      body: body,
    );
  }
}

class _AdminPenaltyCard extends ConsumerWidget {
  final Penalty penalty;

  const _AdminPenaltyCard({required this.penalty});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  penalty.userName ?? penalty.userId,
                  style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: penalty.status == 'active'
                      ? AppColors.error.withValues(alpha: 0.12)
                      : AppColors.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  penalty.status.toUpperCase(),
                  style: AppTextStyles.labelSmall.copyWith(
                    color: penalty.status == 'active' ? AppColors.error : AppColors.secondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${penalty.penaltyType.replaceAll('_', ' ').toUpperCase()} • ${penalty.decision.toUpperCase()}',
            style: AppTextStyles.labelMedium.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(penalty.reason, style: AppTextStyles.bodyMedium),
          if (penalty.endsAt != null) ...[
            const SizedBox(height: 4),
            Text(
              l10n.suspensionEndsAtLabel(
                penalty.endsAt!.toLocal().toIso8601String().split('T').first,
              ),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
            ),
          ],
          if (penalty.appealStatus != 'none') ...[
            const SizedBox(height: 6),
            Text(
              'Appeal (${penalty.appealStatus}): ${penalty.appealReason ?? ''}',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.tertiary),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (penalty.status == 'active')
                OutlinedButton.icon(
                  key: Key('lift_penalty_btn_${penalty.id}'),
                  onPressed: () => _showReasonDialog(
                    context,
                    title: l10n.liftPenaltyButton,
                    l10n: l10n,
                    onSubmit: (reason) async {
                      await ref.read(penaltyRepositoryProvider).liftPenalty(
                            penaltyId: penalty.id,
                            reason: reason,
                          );
                      ref.invalidate(adminPenaltiesProvider);
                    },
                  ),
                  icon: const Icon(Icons.lock_open_rounded, size: 16),
                  label: Text(l10n.liftPenaltyButton),
                ),
              if (penalty.appealStatus == 'pending') ...[
                ElevatedButton(
                  key: Key('approve_appeal_btn_${penalty.id}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    foregroundColor: AppColors.onSecondary,
                  ),
                  onPressed: () => _showReasonDialog(
                    context,
                    title: l10n.approveAppealButton,
                    l10n: l10n,
                    onSubmit: (note) async {
                      await ref.read(penaltyRepositoryProvider).reviewPenaltyAppeal(
                            penaltyId: penalty.id,
                            approve: true,
                            note: note,
                          );
                      ref.invalidate(adminPenaltiesProvider);
                    },
                  ),
                  child: Text(l10n.approveAppealButton),
                ),
                OutlinedButton(
                  key: Key('reject_appeal_btn_${penalty.id}'),
                  onPressed: () => _showReasonDialog(
                    context,
                    title: l10n.rejectAppealButton,
                    l10n: l10n,
                    onSubmit: (note) async {
                      await ref.read(penaltyRepositoryProvider).reviewPenaltyAppeal(
                            penaltyId: penalty.id,
                            approve: false,
                            note: note,
                          );
                      ref.invalidate(adminPenaltiesProvider);
                    },
                  ),
                  child: Text(l10n.rejectAppealButton),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showReasonDialog(
    BuildContext context, {
    required String title,
    required AppLocalizations l10n,
    required Future<void> Function(String text) onSubmit,
  }) async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('penalty_action_reason_field'),
          controller: controller,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: l10n.penaltyReasonLabel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            key: const Key('confirm_penalty_action_btn'),
            onPressed: () async {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.of(ctx).pop();
              await onSubmit(text);
            },
            child: Text(title),
          ),
        ],
      ),
    );
  }
}
