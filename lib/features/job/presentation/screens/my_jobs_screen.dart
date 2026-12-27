import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/domain/user_profile.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../chat/presentation/screens/chat_agreement_screen.dart';
import '../../../preview/domain/preview_data.dart';
import '../../domain/job_post.dart';
import '../job_providers.dart';
import 'post_job_screen.dart';

/// Displays jobs posted by the customer (`public.jobs`) with status & cancel action.
class MyJobsScreen extends ConsumerWidget {
  final UserProfile? profile;

  const MyJobsScreen({super.key, this.profile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final isBangla = lang == 'bn';
    final activeUser = profile ??
        ref.watch(currentUserProfileProvider).valueOrNull ??
        PreviewData.rahimCustomer;

    final jobsAsync = ref.watch(myJobsProvider(activeUser.id));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        title: Text(
          l10n.myJobsTitle,
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.onSurface,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12.0),
            child: Center(child: LanguageTogglePill()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PostJobScreen(profile: activeUser),
            ),
          );
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.postJobTitle),
      ),
      body: SafeArea(
        child: jobsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Text(
                err.toString(),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          data: (jobs) {
            if (jobs.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.work_outline_rounded, size: 48, color: AppColors.textMuted),
                    const SizedBox(height: 12),
                    Text(
                      l10n.jobEmptyMyJobs,
                      style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(myJobsProvider(activeUser.id));
                await ref.read(myJobsProvider(activeUser.id).future);
              },
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                itemCount: jobs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final job = jobs[index];
                  return _JobCard(
                    job: job,
                    lang: lang,
                    isBangla: isBangla,
                    l10n: l10n,
                    onCancel: job.status == 'open'
                        ? () async {
                            await ref.read(jobRepositoryProvider).cancelJob(job.id);
                            ref.invalidate(myJobsProvider(activeUser.id));
                          }
                        : null,
                    onChat: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ChatAgreementScreen(
                            jobId: job.id,
                            receiverId: PreviewData.labour1Id,
                            currentUserId: activeUser.id,
                            workerName: job.title,
                            bookingCode: job.location,
                            totalAmount: job.budget.toInt(),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  final JobPost job;
  final String lang;
  final bool isBangla;
  final AppLocalizations l10n;
  final VoidCallback? onCancel;
  final VoidCallback? onChat;

  const _JobCard({
    required this.job,
    required this.lang,
    required this.isBangla,
    required this.l10n,
    this.onCancel,
    this.onChat,
  });

  @override
  Widget build(BuildContext context) {
    Color statusColor = AppColors.secondary;
    String statusText = l10n.jobStatusOpen;
    if (job.status == 'booked') {
      statusColor = AppColors.primary;
      statusText = l10n.jobStatusBooked;
    } else if (job.status == 'cancelled') {
      statusColor = AppColors.textMuted;
      statusText = l10n.jobStatusCancelled;
    }

    final skillLabel = isBangla
        ? (job.skillNameBn ?? job.skillName ?? '')
        : (job.skillName ?? '');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  job.title,
                  style: AppTextStyles.labelLarge.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusText,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              if (skillLabel.isNotEmpty)
                Text(
                  skillLabel,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                job.location,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
              ),
              Text(
                NumberFormatter.formatCurrency(job.budget, languageCode: lang),
                style: AppTextStyles.labelMedium.copyWith(
                  color: AppColors.secondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${job.workDate.toIso8601String().split('T').first} • ${job.startTime} - ${job.endTime}',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted, fontSize: 11),
          ),
          if (onCancel != null || onChat != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (onChat != null)
                    OutlinedButton.icon(
                      onPressed: onChat,
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                      label: Text(
                        l10n.directChatTitle,
                        style: AppTextStyles.labelSmall.copyWith(color: AppColors.primary),
                      ),
                    ),
                  if (onCancel != null)
                    TextButton(
                      onPressed: onCancel,
                      child: Text(
                        l10n.adminCancel,
                        style: AppTextStyles.labelSmall.copyWith(color: AppColors.error),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
