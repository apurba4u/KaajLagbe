import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../dispute/domain/complaint.dart';
import '../../../dispute/presentation/dispute_providers.dart';
import '../../../dispute/presentation/penalty_providers.dart';

/// Admin Web Complaints & Disputes Desk:
/// Lists complaints, loads private evidence via signed URLs, shows party
/// responses and appeals, and issues audited admin decisions.
class AdminComplaintsDeskScreen extends ConsumerWidget {
  final bool showAppBar;

  const AdminComplaintsDeskScreen({
    super.key,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final complaintsAsync = ref.watch(adminComplaintsProvider);

    final body = complaintsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(err.toString(), style: AppTextStyles.bodyMedium),
        ),
      ),
      data: (complaints) {
        if (complaints.isEmpty) {
          return Center(
            child: Text(
              l10n.adminComplaintsDeskTitle,
              style: AppTextStyles.bodyLarge.copyWith(color: AppColors.textMuted),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: complaints.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            return _AdminComplaintCard(complaint: complaints[index]);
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
        title: Text(l10n.adminComplaintsDeskTitle),
        backgroundColor: AppColors.surface,
      ),
      body: body,
    );
  }
}

class _AdminComplaintCard extends ConsumerWidget {
  final Complaint complaint;

  const _AdminComplaintCard({required this.complaint});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final repo = ref.read(disputeRepositoryProvider);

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
                  '${complaint.complainantName ?? complaint.complainantId} vs ${complaint.againstName ?? complaint.againstId}',
                  style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  complaint.status.toUpperCase(),
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            complaint.category.replaceAll('_', ' ').toUpperCase(),
            style: AppTextStyles.labelMedium.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(complaint.reason, style: AppTextStyles.bodyMedium),
          if (complaint.evidence.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final ev in complaint.evidence)
                  FutureBuilder<String?>(
                    future: repo.createSignedEvidenceUrl(ev.filePath),
                    builder: (context, snap) {
                      return Chip(
                        avatar: const Icon(Icons.photo_outlined, size: 16),
                        label: Text(
                          snap.data != null ? ev.filePath.split('/').last : 'Loading...',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
          if (complaint.responses.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final resp in complaint.responses)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Response: ${resp.message}',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                ),
              ),
          ],
          if (complaint.appeals.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final ap in complaint.appeals)
              Text(
                'Appeal: ${ap.reason}',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.tertiary),
              ),
          ],
          if (complaint.decision != null) ...[
            const SizedBox(height: 8),
            Text(
              'Decision: ${complaint.decision} — ${complaint.decisionNote ?? ''}',
              style: AppTextStyles.labelMedium.copyWith(
                color: AppColors.secondary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                key: Key('issue_decision_btn_${complaint.id}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                ),
                onPressed: () => _showDecisionDialog(context, ref, l10n),
                icon: const Icon(Icons.gavel_rounded, size: 16),
                label: Text(l10n.issueDecisionButton),
              ),
              if (complaint.decision == 'partial' || complaint.decision == 'confirmed')
                OutlinedButton.icon(
                  key: Key('apply_penalty_btn_${complaint.id}'),
                  onPressed: () => _showApplyPenaltyDialog(context, ref, l10n),
                  icon: const Icon(Icons.block_rounded, size: 16, color: AppColors.error),
                  label: Text(l10n.applyPenaltyButton),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showApplyPenaltyDialog(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    String penaltyType = 'temporary_suspension';
    final reasonController = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l10n.applyPenaltyButton),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: penaltyType,
                items: const [
                  DropdownMenuItem(
                    value: 'temporary_suspension',
                    child: Text('Temporary Suspension (7d)'),
                  ),
                  DropdownMenuItem(
                    value: 'booking_restriction',
                    child: Text('Booking Restriction'),
                  ),
                  DropdownMenuItem(
                    value: 'payout_hold',
                    child: Text('Payout Hold'),
                  ),
                  DropdownMenuItem(
                    value: 'score_correction',
                    child: Text('Score Correction'),
                  ),
                  DropdownMenuItem(
                    value: 'permanent_ban',
                    child: Text('Permanent Ban (3+ confirmed)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => penaltyType = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.penaltyReasonLabel,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            ElevatedButton(
              onPressed: () async {
                final reason = reasonController.text.trim();
                if (reason.isEmpty) return;
                Navigator.of(ctx).pop();
                try {
                  await ref.read(penaltyRepositoryProvider).applyPenalty(
                        complaintId: complaint.id,
                        userId: complaint.againstId,
                        penaltyType: penaltyType,
                        reason: reason,
                      );
                  ref.invalidate(adminPenaltiesProvider);
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(e.toString().replaceFirst('Exception: ', '')),
                      backgroundColor: AppColors.error,
                    ),
                  );
                }
              },
              child: Text(l10n.applyPenaltyButton),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDecisionDialog(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    String selectedDecision = 'no_violation';
    final noteController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l10n.issueDecisionButton),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedDecision,
                items: [
                  DropdownMenuItem(
                    value: 'no_violation',
                    child: Text(l10n.decisionNoViolation),
                  ),
                  DropdownMenuItem(
                    value: 'partial',
                    child: Text(l10n.decisionPartial),
                  ),
                  DropdownMenuItem(
                    value: 'confirmed',
                    child: Text(l10n.decisionConfirmed),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => selectedDecision = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('admin_decision_note_field'),
                controller: noteController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.decisionNoteLabel,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            ElevatedButton(
              key: const Key('confirm_decision_btn'),
              onPressed: () async {
                final note = noteController.text.trim();
                if (note.isEmpty) return;
                Navigator.of(ctx).pop();
                await ref.read(disputeRepositoryProvider).adminIssueDecision(
                      complaintId: complaint.id,
                      decision: selectedDecision,
                      decisionNote: note,
                    );
                ref.invalidate(adminComplaintsProvider);
              },
              child: Text(l10n.issueDecisionButton),
            ),
          ],
        ),
      ),
    );
  }
}
