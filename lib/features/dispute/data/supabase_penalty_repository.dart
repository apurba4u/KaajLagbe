import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/penalty.dart';
import '../domain/penalty_repository.dart';

/// Supabase RPC-backed implementation of [PenaltyRepository].
class SupabasePenaltyRepository implements PenaltyRepository {
  final SupabaseClient _supabase;

  SupabasePenaltyRepository(this._supabase);

  @override
  Future<List<Penalty>> getMyPenalties() async {
    final rows = await _supabase
        .from('penalties')
        .select()
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((e) => Penalty.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<Penalty>> getAllPenaltiesForAdmin() async {
    final rows = await _supabase
        .from('penalties')
        .select('*, user:users!penalties_user_id_fkey(full_name)')
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((e) => Penalty.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<Penalty> applyPenalty({
    required String complaintId,
    required String userId,
    required String penaltyType,
    required String reason,
    int durationDays = 7,
    String? evidenceRef,
  }) async {
    final res = await _supabase.rpc('admin_apply_penalty', params: {
      'p_complaint_id': complaintId,
      'p_user_id': userId,
      'p_penalty_type': penaltyType,
      'p_reason': reason,
      'p_duration_days': durationDays,
      'p_evidence_ref': ?evidenceRef,
    });
    return Penalty.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Penalty> liftPenalty({
    required String penaltyId,
    required String reason,
  }) async {
    final res = await _supabase.rpc('admin_lift_penalty', params: {
      'p_penalty_id': penaltyId,
      'p_reason': reason,
    });
    return Penalty.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Penalty> appealPenalty({
    required String penaltyId,
    required String reason,
  }) async {
    final res = await _supabase.rpc('appeal_penalty', params: {
      'p_penalty_id': penaltyId,
      'p_reason': reason,
    });
    return Penalty.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Penalty> reviewPenaltyAppeal({
    required String penaltyId,
    required bool approve,
    required String note,
  }) async {
    final res = await _supabase.rpc('admin_review_penalty_appeal', params: {
      'p_penalty_id': penaltyId,
      'p_approve': approve,
      'p_note': note,
    });
    return Penalty.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<String> refreshMyAccountStatus() async {
    final res = await _supabase.rpc('refresh_my_account_status');
    return res as String;
  }
}
