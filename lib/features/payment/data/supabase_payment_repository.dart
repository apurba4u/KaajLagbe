import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/payment_models.dart';
import '../domain/payment_repository.dart';

/// Supabase RPC-backed implementation of [PaymentRepository].
class SupabasePaymentRepository implements PaymentRepository {
  final SupabaseClient _supabase;

  SupabasePaymentRepository(this._supabase);

  @override
  Future<SandboxPayment?> getPaymentForBooking(String bookingId) async {
    final rows = await _supabase
        .from('payments')
        .select()
        .eq('booking_id', bookingId)
        .order('created_at', ascending: false)
        .limit(1);
    final list = rows as List<dynamic>;
    if (list.isEmpty) return null;
    return SandboxPayment.fromJson(Map<String, dynamic>.from(list.first as Map));
  }

  @override
  Future<SandboxPayout?> getPayoutForBooking(String bookingId) async {
    final row = await _supabase
        .from('payouts')
        .select()
        .eq('booking_id', bookingId)
        .maybeSingle();
    if (row == null) return null;
    return SandboxPayout.fromJson(Map<String, dynamic>.from(row));
  }

  @override
  Future<SandboxPayment> createSandboxPayment({
    required String bookingId,
    required String idempotencyKey,
    required String providerMethod,
    String simulateOutcome = 'success',
  }) async {
    final res = await _supabase.rpc('create_sandbox_payment', params: {
      'p_booking_id': bookingId,
      'p_idempotency_key': idempotencyKey,
      'p_provider_method': providerMethod,
      'p_simulate_outcome': simulateOutcome,
    });
    return SandboxPayment.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<SandboxPayout> releasePayoutSandbox({
    required String bookingId,
  }) async {
    final res = await _supabase.rpc('release_payout_sandbox', params: {
      'p_booking_id': bookingId,
    });
    return SandboxPayout.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<List<SandboxPayment>> getAllPaymentsForAdmin() async {
    final rows = await _supabase
        .from('payments')
        .select('*, customer:users!payments_customer_id_fkey(full_name)')
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((e) => SandboxPayment.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<SandboxPayout>> getAllPayoutsForAdmin() async {
    final rows = await _supabase
        .from('payouts')
        .select('*, labour:users!payouts_labour_id_fkey(full_name)')
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((e) => SandboxPayout.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<SandboxRefund> adminIssueRefund({
    required String paymentId,
    required String reason,
  }) async {
    final res = await _supabase.rpc('admin_issue_refund', params: {
      'p_payment_id': paymentId,
      'p_reason': reason,
    });
    return SandboxRefund.fromJson(Map<String, dynamic>.from(res as Map));
  }
}
