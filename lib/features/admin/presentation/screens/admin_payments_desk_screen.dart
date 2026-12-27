import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../payment/domain/payment_models.dart';
import '../../../payment/presentation/payment_providers.dart';

/// Admin Web Payments & Payouts Desk (Sandbox):
/// Lists sandbox payments, held/pending payouts, and lets admins issue refunds.
class AdminPaymentsDeskScreen extends ConsumerWidget {
  final bool showAppBar;

  const AdminPaymentsDeskScreen({
    super.key,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final langCode = Localizations.localeOf(context).languageCode;
    final paymentsAsync = ref.watch(adminPaymentsProvider);
    final payoutsAsync = ref.watch(adminPayoutsProvider);

    final body = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.tertiaryContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.tertiary.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.science_rounded, color: AppColors.tertiary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.sandboxNotice,
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.onSurface),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          l10n.heldPayoutsSection,
          style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        payoutsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Text(err.toString(), style: AppTextStyles.bodySmall),
          data: (payouts) {
            if (payouts.isEmpty) {
              return Text(
                '—',
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textMuted),
              );
            }
            return Column(
              children: payouts
                  .map((p) => _PayoutCard(payout: p, langCode: langCode, l10n: l10n))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 24),
        Text(
          l10n.allPaymentsSection,
          style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        paymentsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Text(err.toString(), style: AppTextStyles.bodySmall),
          data: (payments) {
            if (payments.isEmpty) {
              return Text(
                '—',
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textMuted),
              );
            }
            return Column(
              children: payments
                  .map((p) => _PaymentCard(payment: p, langCode: langCode, l10n: l10n))
                  .toList(),
            );
          },
        ),
      ],
    );

    if (!showAppBar) {
      return Scaffold(backgroundColor: AppColors.background, body: body);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(l10n.adminPaymentsDeskTitle),
        backgroundColor: AppColors.surface,
      ),
      body: body,
    );
  }
}

class _PayoutCard extends StatelessWidget {
  final SandboxPayout payout;
  final String langCode;
  final AppLocalizations l10n;

  const _PayoutCard({
    required this.payout,
    required this.langCode,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final isHeld = payout.status == 'held';
    final statusColor = isHeld
        ? AppColors.error
        : payout.status == 'released'
            ? AppColors.secondary
            : AppColors.tertiary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isHeld ? AppColors.error.withValues(alpha: 0.4) : AppColors.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                payout.labourName ?? payout.labourId,
                style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
              ),
              Text(
                NumberFormatter.formatCurrency(payout.amount, languageCode: langCode),
                style: AppTextStyles.titleMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l10n.payoutStatusLabel(payout.status.toUpperCase()),
            style: AppTextStyles.labelMedium.copyWith(
              color: statusColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (payout.holdReason != null) ...[
            const SizedBox(height: 4),
            Text(
              payout.holdReason!,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentCard extends ConsumerWidget {
  final SandboxPayment payment;
  final String langCode;
  final AppLocalizations l10n;

  const _PaymentCard({
    required this.payment,
    required this.langCode,
    required this.l10n,
  });

  Future<void> _showRefundDialog(BuildContext context, WidgetRef ref) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RefundReasonDialog(l10n: l10n),
    );
    if (reason == null || reason.isEmpty || !context.mounted) return;

    try {
      await ref.read(paymentRepositoryProvider).adminIssueRefund(
            paymentId: payment.id,
            reason: reason,
          );
      ref.invalidate(adminPaymentsProvider);
      ref.invalidate(adminPayoutsProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.refundIssuedSuccess),
          backgroundColor: AppColors.secondary,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusColor = payment.status == 'paid'
        ? AppColors.secondary
        : payment.status == 'failed'
            ? AppColors.error
            : AppColors.tertiary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                payment.customerName ?? payment.customerId,
                style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
              ),
              Text(
                NumberFormatter.formatCurrency(payment.amount, languageCode: langCode),
                style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${l10n.paymentStatusLabel(payment.status.toUpperCase())} • ${payment.providerMethod.toUpperCase()}',
            style: AppTextStyles.labelMedium.copyWith(
              color: statusColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (payment.providerRef != null)
            Text(
              'Ref: ${payment.providerRef}',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
            ),
          if (payment.status == 'paid') ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: Key('issue_refund_btn_${payment.id}'),
              onPressed: () => _showRefundDialog(context, ref),
              icon: const Icon(Icons.reply_rounded, size: 18),
              label: Text(l10n.issueRefundButton),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RefundReasonDialog extends StatefulWidget {
  final AppLocalizations l10n;

  const _RefundReasonDialog({required this.l10n});

  @override
  State<_RefundReasonDialog> createState() => _RefundReasonDialogState();
}

class _RefundReasonDialogState extends State<_RefundReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.l10n.issueRefundButton),
      content: TextField(
        key: const Key('refund_reason_field'),
        controller: _controller,
        maxLines: 2,
        decoration: InputDecoration(
          labelText: widget.l10n.refundReasonLabel,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.adminCancel),
        ),
        ElevatedButton(
          key: const Key('confirm_refund_btn'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.l10n.issueRefundButton),
        ),
      ],
    );
  }
}
