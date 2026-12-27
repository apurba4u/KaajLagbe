import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_payment_repository.dart';
import '../data/supabase_payment_repository.dart';
import '../domain/payment_models.dart';
import '../domain/payment_repository.dart';

/// Provides [PaymentRepository] (uses preview data in Design Preview Mode).
final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewPaymentRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabasePaymentRepository(supabase);
  } catch (_) {
    return PreviewPaymentRepository();
  }
});

/// Fetches the latest sandbox payment for a given [bookingId].
final bookingPaymentProvider =
    FutureProvider.autoDispose.family<SandboxPayment?, String>((ref, bookingId) async {
  return ref.watch(paymentRepositoryProvider).getPaymentForBooking(bookingId);
});

/// Fetches the simulated payout for a given [bookingId].
final bookingPayoutProvider =
    FutureProvider.autoDispose.family<SandboxPayout?, String>((ref, bookingId) async {
  return ref.watch(paymentRepositoryProvider).getPayoutForBooking(bookingId);
});

/// Fetches all sandbox payments for the Admin Payments Desk.
final adminPaymentsProvider =
    FutureProvider.autoDispose<List<SandboxPayment>>((ref) async {
  return ref.watch(paymentRepositoryProvider).getAllPaymentsForAdmin();
});

/// Fetches all simulated payouts for the Admin Payments Desk.
final adminPayoutsProvider =
    FutureProvider.autoDispose<List<SandboxPayout>>((ref) async {
  return ref.watch(paymentRepositoryProvider).getAllPayoutsForAdmin();
});
