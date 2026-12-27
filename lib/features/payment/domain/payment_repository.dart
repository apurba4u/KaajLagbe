import 'payment_models.dart';

/// Contract for Secure Payment (Sandbox) operations.
/// No real money is held or moved.
abstract class PaymentRepository {
  Future<SandboxPayment?> getPaymentForBooking(String bookingId);

  Future<SandboxPayout?> getPayoutForBooking(String bookingId);

  Future<SandboxPayment> createSandboxPayment({
    required String bookingId,
    required String idempotencyKey,
    required String providerMethod,
    String simulateOutcome = 'success',
  });

  Future<SandboxPayout> releasePayoutSandbox({
    required String bookingId,
  });

  Future<List<SandboxPayment>> getAllPaymentsForAdmin();

  Future<List<SandboxPayout>> getAllPayoutsForAdmin();

  Future<SandboxRefund> adminIssueRefund({
    required String paymentId,
    required String reason,
  });
}
