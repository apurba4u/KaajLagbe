import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../admin_providers.dart';
import 'admin_verification_desk_screen.dart';

/// Admin Operations Dashboard & Overview screen wired to real Supabase data
/// (and [PreviewAdminRepository] in Design Preview Mode).
class AdminOverviewScreen extends ConsumerWidget {
  final bool showAppBar;
  final VoidCallback? onOpenVerificationDesk;

  const AdminOverviewScreen({
    super.key,
    this.showAppBar = true,
    this.onOpenVerificationDesk,
  });

  String _formatCount(int count, String lang) {
    return lang == 'bn' ? NumberFormatter.toBengaliDigits(count) : count.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final isBangla = lang == 'bn';
    final statsAsync = ref.watch(adminOverviewStatsProvider);

    final bodyContent = SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(adminOverviewStatsProvider);
          await ref.read(adminOverviewStatsProvider.future);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // System Health & Header Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.outline),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: AppColors.secondary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_rounded, color: Colors.white, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppConstants.appName,
                            style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            isBangla
                                ? 'জাতীয় পরিচয়পত্র যাচাই ও প্ল্যাটফর্ম নিয়ন্ত্রণ ডেস্ক'
                                : 'National ID Verification & Marketplace Control Desk',
                            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.adminRefresh,
                      onPressed: () => ref.invalidate(adminOverviewStatsProvider),
                      icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              statsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (err, _) => Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        err.toString(),
                        style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => ref.invalidate(adminOverviewStatsProvider),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(l10n.adminRefresh),
                      ),
                    ],
                  ),
                ),
                data: (stats) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // KPI Bento Grid (2x2 on narrow or 4-col on wide via Wrap/LayoutBuilder)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 560;
                        final cards = [
                          _buildKpiCard(
                            icon: Icons.pending_actions_rounded,
                            iconColor: AppColors.tertiary,
                            title: _formatCount(stats.pendingVerifications, lang),
                            label: l10n.adminPendingVerifications,
                          ),
                          _buildKpiCard(
                            icon: Icons.people_outline_rounded,
                            iconColor: AppColors.primary,
                            title: _formatCount(stats.totalUsers, lang),
                            label: l10n.adminTotalUsers,
                          ),
                          _buildKpiCard(
                            icon: Icons.handyman_rounded,
                            iconColor: AppColors.secondary,
                            title: _formatCount(stats.totalLabours, lang),
                            label: l10n.adminTotalLabours,
                          ),
                          _buildKpiCard(
                            icon: Icons.person_outline_rounded,
                            iconColor: AppColors.primary,
                            title: _formatCount(stats.totalCustomers, lang),
                            label: l10n.adminTotalCustomers,
                          ),
                        ];

                        if (isWide) {
                          return Row(
                            children: [
                              for (int i = 0; i < cards.length; i++) ...[
                                Expanded(child: cards[i]),
                                if (i < cards.length - 1) const SizedBox(width: 10),
                              ],
                            ],
                          );
                        }

                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: cards[0]),
                                const SizedBox(width: 10),
                                Expanded(child: cards[1]),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(child: cards[2]),
                                const SizedBox(width: 10),
                                Expanded(child: cards[3]),
                              ],
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 20),

                    // Quick Actions
                    Text(
                      isBangla ? 'অ্যাডমিন অ্যাকশন' : 'Admin Actions',
                      style: AppTextStyles.labelLarge.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),

                    InkWell(
                      onTap: onOpenVerificationDesk ??
                          () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const AdminVerificationDeskScreen(),
                              ),
                            );
                          },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.outline),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.assignment_ind_rounded,
                                  color: AppColors.primary, size: 22),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.adminVerificationDesk,
                                    style: AppTextStyles.labelMedium
                                        .copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isBangla
                                        ? 'অপেক্ষমাণ এনআইডি ও পাসপোর্ট নথি পর্যালোচনা করুন'
                                        : 'Review pending NID and Passport documents',
                                    style: AppTextStyles.bodySmall
                                        .copyWith(color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios_rounded,
                                size: 16, color: AppColors.textMuted),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Recent Verifications
                    Text(
                      isBangla ? 'সাম্প্রতিক ভেরিফিকেশন রেকর্ড' : 'Recent Verifications',
                      style: AppTextStyles.labelLarge.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),

                    if (stats.recentVerifications.isEmpty)
                      Text(
                        l10n.adminNoPendingVerifications,
                        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                      )
                    else
                      ...stats.recentVerifications.map((item) {
                        final status = item.verification.status;
                        Color statusColor = AppColors.tertiary;
                        String statusLabel = isBangla ? 'অপেক্ষমাণ' : 'Pending Review';
                        if (status == 'approved') {
                          statusColor = AppColors.secondary;
                          statusLabel = isBangla ? 'অনুমোদিত' : 'Approved';
                        } else if (status == 'rejected') {
                          statusColor = AppColors.error;
                          statusLabel = isBangla ? 'প্রত্যাখ্যাত' : 'Rejected';
                        }

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: _buildAuditTile(
                            name: item.userName,
                            role: item.userRole,
                            docType:
                                '${item.verification.documentType.toUpperCase()}-${item.verification.documentNumber}',
                            status: statusLabel,
                            statusColor: statusColor,
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!showAppBar) {
      return ColoredBox(color: AppColors.background, child: bodyContent);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.admin_panel_settings_rounded,
                  color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l10n.adminOverview,
                style: AppTextStyles.headlineSmall.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12.0),
            child: Center(child: LanguageTogglePill()),
          ),
        ],
      ),
      body: bodyContent,
    );
  }

  Widget _buildKpiCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(height: 6),
          Text(
            title,
            style: AppTextStyles.headlineSmall.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(color: AppColors.textMuted, fontSize: 10),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildAuditTile({
    required String name,
    required String role,
    required String docType,
    required String status,
    required Color statusColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name ($role)',
                  style: AppTextStyles.labelMedium.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  docType,
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              status,
              style: AppTextStyles.labelSmall.copyWith(
                color: statusColor,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
