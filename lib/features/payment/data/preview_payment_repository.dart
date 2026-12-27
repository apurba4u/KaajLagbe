import '../../preview/domain/preview_data.dart';
import '../domain/payment_models.dart';
import '../domain/payment_repository.dart';

/// In-memory preview implementation of [PaymentRepository] for Design Preview Mode
/// and widget testing. Simulates idempotency, failure handling, dispute holds, and refunds.
class PreviewPaymentRepository implements PaymentRepository {
  final List<SandboxPayment> _payments = [
    SandboxPayment(
      id: 'preview-pay-1',
      bookingId: 'preview-booking-1',
      customerId: PreviewData.customer1Id,
      amount: 700,
      status: 'paid',
      idempotencyKey: 'idem-preview-1',
      providerRef: 'SIM-OK-849201',
      providerMethod: 'bkash',
      simulated: true,
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      customerName: 'Rahim Uddin',
    ),
    SandboxPayment(
      id: 'preview-pay-2',
      bookingId: 'preview-booking-disputed',
      customerId: PreviewData.customer2Id,
      amount: 1200,
      status: 'paid',
      idempotencyKey: 'idem-preview-2',
      providerRef: 'SIM-OK-849202',
      providerMethod: 'nagad',
      simulated: true,
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      customerName: 'Sadia Akter',
    ),
  ];

  final List<SandboxPayout> _payouts = [
    SandboxPayout(
      id: 'preview-payout-1',
      bookingId: 'preview-booking-1',
      labourId: PreviewData.labour1Id,
      amount: 700,
      status: 'pending',
      simulated: true,
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      labourName: 'Karim Mia',
    ),
    SandboxPayout(
      id: 'preview-payout-2',
      bookingId: 'preview-booking-disputed',
      labourId: PreviewData.labour2Id,
      amount: 1200,
      status: 'held',
      simulated: true,
      holdReason: 'Held due to active dispute or open complaint.',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      labourName: 'Jamal Hossain',
    ),
  ];

  final Set<String> disputedBookingIds = {'preview-booking-disputed'};
  final List<SandboxRefund> _refunds = [];

  @override
  Future<SandboxPayment?> getPaymentForBooking(String bookingId) async {
    final matches = _payments.where((p) => p.bookingId == bookingId).toList();
    if (matches.isEmpty) return null;
    return matches.first;
  }

  @override
  Future<SandboxPayout?> getPayoutForBooking(String bookingId) async {
    final matches = _payouts.where((p) => p.bookingId == bookingId).toList();
    if (matches.isEmpty) return null;
    return matches.first;
  }

  @override
  Future<SandboxPayment> createSandboxPayment({
    required String bookingId,
    required String idempotencyKey,
    required String providerMethod,
    String simulateOutcome = 'success',
  }) async {
    if (idempotencyKey.trim().isEmpty) {
      throw Exception('Idempotency key is required.');
    }

    // Idempotency check: return existing row for same key
    final existingByKey =
        _payments.where((p) => p.idempotencyKey == idempotencyKey.trim()).toList();
    if (existingByKey.isNotEmpty) {
      return existingByKey.first;
    }

    // One non-failed payment per booking
    final existingPaid = _payments.where(
      (p) =>
          p.bookingId == bookingId &&
          (p.status == 'paid' || p.status == 'pending' || p.status == 'refunded'),
    );
    if (existingPaid.isNotEmpty) {
      throw Exception('Duplicate payment: A payment already exists for this booking.');
    }

    final isFailed = simulateOutcome == 'failed';
    final payment = SandboxPayment(
      id: 'preview-pay-${DateTime.now().microsecondsSinceEpoch}',
      bookingId: bookingId,
      customerId: PreviewData.customer1Id,
      amount: 700,
      status: isFailed ? 'failed' : 'paid',
      idempotencyKey: idempotencyKey.trim(),
      providerRef: isFailed ? 'SIM-FAIL-DEMO' : 'SIM-OK-DEMO',
      providerMethod: providerMethod,
      simulated: true,
      createdAt: DateTime.now(),
      customerName: 'Rahim Uddin',
    );
    _payments.insert(0, payment);

    if (!isFailed) {
      _payouts.insert(
        0,
        SandboxPayout(
          id: 'preview-payout-${DateTime.now().microsecondsSinceEpoch}',
          bookingId: bookingId,
          labourId: PreviewData.labour1Id,
          amount: 700,
          status: 'pending',
          simulated: true,
          createdAt: DateTime.now(),
          labourName: 'Karim Mia',
        ),
      );
    }

    return payment;
  }

  @override
  Future<SandboxPayout> releasePayoutSandbox({
    required String bookingId,
  }) async {
    final idx = _payouts.indexWhere((p) => p.bookingId == bookingId);
    if (idx == -1) {
      throw Exception('Payout record not found.');
    }
    if (disputedBookingIds.contains(bookingId)) {
      final held = _payouts[idx].copyWith(
        status: 'held',
        holdReason: 'Held due to active dispute or open complaint.',
      );
      _payouts[idx] = held;
      return held;
    }
    final released = _payouts[idx].copyWith(
      status: 'released',
      releasedAt: DateTime.now(),
    );
    _payouts[idx] = released;
    return released;
  }

  @override
  Future<List<SandboxPayment>> getAllPaymentsForAdmin() async {
    return List<SandboxPayment>.from(_payments);
  }

  @override
  Future<List<SandboxPayout>> getAllPayoutsForAdmin() async {
    return List<SandboxPayout>.from(_payouts);
  }

  @override
  Future<SandboxRefund> adminIssueRefund({
    required String paymentId,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw Exception('Refund reason is required.');
    }
    final idx = _payments.indexWhere((p) => p.id == paymentId);
    if (idx == -1) throw Exception('Payment not found.');
    if (_payments[idx].status != 'paid') {
      throw Exception('Only paid payments can be refunded.');
    }
    _payments[idx] = _payments[idx].copyWith(status: 'refunded');

    final payoutIdx =
        _payouts.indexWhere((p) => p.bookingId == _payments[idx].bookingId);
    if (payoutIdx != -1) {
      _payouts[payoutIdx] = _payouts[payoutIdx].copyWith(
        status: 'held',
        holdReason: 'Refunded: ${reason.trim()}',
      );
    }

    final refund = SandboxRefund(
      id: 'preview-refund-${DateTime.now().microsecondsSinceEpoch}',
      paymentId: paymentId,
      bookingId: _payments[idx].bookingId,
      reason: reason.trim(),
      decidedBy: 'admin',
      createdAt: DateTime.now(),
    );
    _refunds.insert(0, refund);
    return refund;
  }
}
