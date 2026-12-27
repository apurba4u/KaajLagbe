import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/admin_repository.dart';
import '../admin_providers.dart';

/// Admin Verification Review Desk Screen wired to Supabase `identity_verifications`,
/// short-expiry signed URLs from `identity-documents`, and `review_identity_verification` RPC.
class AdminVerificationDeskScreen extends ConsumerStatefulWidget {
  final bool showAppBar;

  const AdminVerificationDeskScreen({
    super.key,
    this.showAppBar = true,
  });

  @override
  ConsumerState<AdminVerificationDeskScreen> createState() =>
      _AdminVerificationDeskScreenState();
}

class _AdminVerificationDeskScreenState
    extends ConsumerState<AdminVerificationDeskScreen> {
  final Set<String> _processingIds = {};

  Future<void> _handleApprove(AdminVerificationItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final id = item.verification.id;
    setState(() => _processingIds.add(id));

    try {
      await ref.read(adminRepositoryProvider).reviewVerification(
            verificationId: id,
            status: 'approved',
          );
      ref.invalidate(pendingVerificationsProvider);
      ref.invalidate(adminOverviewStatsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.adminApprovedSuccess),
          backgroundColor: AppColors.secondary,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(id));
      }
    }
  }

  Future<void> _handleReject(AdminVerificationItem item) async {
    final l10n = AppLocalizations.of(context)!;

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => _RejectReasonDialog(l10n: l10n),
    );

    if (reason == null || reason.isEmpty || !mounted) return;

    final id = item.verification.id;
    setState(() => _processingIds.add(id));

    try {
      await ref.read(adminRepositoryProvider).reviewVerification(
            verificationId: id,
            status: 'rejected',
            rejectionReason: reason,
          );
      ref.invalidate(pendingVerificationsProvider);
      ref.invalidate(adminOverviewStatsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.adminRejectedSuccess),
          backgroundColor: AppColors.error,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(id));
      }
    }
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isBangla = Localizations.localeOf(context).languageCode == 'bn';
    final pendingAsync = ref.watch(pendingVerificationsProvider);

    final bodyContent = SafeArea(
      child: pendingAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 40, color: AppColors.error),
                const SizedBox(height: 12),
                Text(
                  err.toString(),
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => ref.invalidate(pendingVerificationsProvider),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(l10n.adminRefresh),
                ),
              ],
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.verified_outlined, size: 48, color: AppColors.secondary),
                  const SizedBox(height: 12),
                  Text(
                    l10n.adminNoPendingVerifications,
                    style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => ref.invalidate(pendingVerificationsProvider),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(l10n.adminRefresh),
                  ),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(pendingVerificationsProvider);
              await ref.read(pendingVerificationsProvider.future);
            },
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                final item = items[index];
                final v = item.verification;
                final isBusy = _processingIds.contains(v.id);

                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.tertiary.withValues(alpha: 0.5),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.onSurface.withValues(alpha: 0.03),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(
                                  v.documentType == 'nid'
                                      ? Icons.badge_rounded
                                      : Icons.flight_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    '${item.userName} (${item.userRole})',
                                    style: AppTextStyles.labelLarge
                                        .copyWith(fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.tertiary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isBangla ? 'অপেক্ষমাণ' : 'Pending Review',
                              style: AppTextStyles.labelSmall.copyWith(
                                color: AppColors.tertiary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${v.documentType.toUpperCase()}: ${v.documentNumber}',
                        style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (item.userPhone != null)
                        Text(
                          item.userPhone!,
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textMuted, fontSize: 11),
                        ),
                      Text(
                        'Submitted: ${_formatDate(v.createdAt)}',
                        style: AppTextStyles.bodySmall
                            .copyWith(color: AppColors.textMuted, fontSize: 11),
                      ),
                      const SizedBox(height: 12),

                      // Document Attachments via short-expiry Signed URLs
                      Row(
                        children: [
                          Expanded(
                            child: _SignedDocPreviewCard(
                              label: 'Front',
                              icon: Icons.credit_card_rounded,
                              path: v.frontPath,
                              notFoundText: l10n.adminFileNotFound,
                            ),
                          ),
                          if (v.backPath != null) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SignedDocPreviewCard(
                                label: 'Back',
                                icon: Icons.flip_to_back_rounded,
                                path: v.backPath!,
                                notFoundText: l10n.adminFileNotFound,
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          Expanded(
                            child: _SignedDocPreviewCard(
                              label: 'Selfie',
                              icon: Icons.face_rounded,
                              path: v.selfiePath,
                              notFoundText: l10n.adminFileNotFound,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.error,
                                side: const BorderSide(color: AppColors.error),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              icon: const Icon(Icons.close_rounded, size: 16),
                              label: Text(l10n.adminReject),
                              onPressed: isBusy ? null : () => _handleReject(item),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.secondary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              icon: isBusy
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check_rounded, size: 16),
                              label: Text(l10n.adminApprove),
                              onPressed: isBusy ? null : () => _handleApprove(item),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );

    if (!widget.showAppBar) {
      return ColoredBox(color: AppColors.background, child: bodyContent);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        title: Text(
          l10n.adminVerificationDesk,
          style: AppTextStyles.headlineSmall.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.onSurface,
          ),
        ),
        actions: [
          IconButton(
            tooltip: l10n.adminRefresh,
            onPressed: () => ref.invalidate(pendingVerificationsProvider),
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
          ),
          const Padding(
            padding: EdgeInsets.only(right: 12.0),
            child: Center(child: LanguageTogglePill()),
          ),
        ],
      ),
      body: bodyContent,
    );
  }
}

class _SignedDocPreviewCard extends ConsumerWidget {
  final String label;
  final IconData icon;
  final String path;
  final String notFoundText;

  const _SignedDocPreviewCard({
    required this.label,
    required this.icon,
    required this.path,
    required this.notFoundText,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedUrlAsync = ref.watch(signedDocUrlProvider(path));

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(fontWeight: FontWeight.bold, fontSize: 10),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 76,
            width: double.infinity,
            child: signedUrlAsync.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (_, _) => _buildNotFound(),
              data: (url) {
                if (url == null || url.isEmpty) {
                  return _buildNotFound();
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _buildNotFound(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          Text(
            path.split('/').last,
            style: AppTextStyles.bodySmall.copyWith(fontSize: 8, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildNotFound() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20, color: AppColors.textMuted),
        const SizedBox(height: 4),
        Text(
          notFoundText,
          style: AppTextStyles.bodySmall.copyWith(fontSize: 9, color: AppColors.textMuted),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _RejectReasonDialog extends StatefulWidget {
  final AppLocalizations l10n;

  const _RejectReasonDialog({required this.l10n});

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        widget.l10n.adminRejectTitle,
        style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('reject_reason_field'),
            controller: _reasonCtrl,
            maxLines: 3,
            style: AppTextStyles.bodySmall,
            decoration: InputDecoration(
              hintText: widget.l10n.adminRejectReasonHint,
              errorText: _validationError,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.outline),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.adminCancel),
        ),
        ElevatedButton(
          key: const Key('confirm_reject_button'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.error,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            final text = _reasonCtrl.text.trim();
            if (text.isEmpty) {
              setState(() {
                _validationError = widget.l10n.adminRejectReasonRequired;
              });
              return;
            }
            Navigator.of(context).pop(text);
          },
          child: Text(widget.l10n.adminConfirmReject),
        ),
      ],
    );
  }
}
