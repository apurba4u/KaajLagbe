import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/complaint.dart';
import '../domain/dispute_repository.dart';

/// Supabase-backed implementation of [DisputeRepository].
class SupabaseDisputeRepository implements DisputeRepository {
  final SupabaseClient _supabase;

  SupabaseDisputeRepository(this._supabase);

  @override
  Future<String> uploadEvidence({
    required String userId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path = '$userId/${ts}_$cleanName';
    await _supabase.storage.from('complaint-evidence').uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );
    return path;
  }

  @override
  Future<String?> createSignedEvidenceUrl(String filePath) async {
    try {
      return await _supabase.storage
          .from('complaint-evidence')
          .createSignedUrl(filePath, 300);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Complaint> submitComplaint({
    required String bookingId,
    required String category,
    required String reason,
    List<String> evidencePaths = const [],
  }) async {
    final res = await _supabase.rpc('submit_complaint', params: {
      'p_booking_id': bookingId,
      'p_category': category,
      'p_reason': reason,
      'p_evidence_paths': evidencePaths,
    });
    return Complaint.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<List<Complaint>> getMyComplaints() async {
    final rows = await _supabase
        .from('complaints')
        .select(
          '*, complainant:users!complaints_complainant_id_fkey(full_name), '
          'against:users!complaints_against_id_fkey(full_name), '
          'complaint_evidence(*), complaint_responses(*), appeals(*)',
        )
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map((e) => Complaint.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<Complaint>> getAllComplaintsForAdmin() async {
    final rows = await _supabase
        .from('complaints')
        .select(
          '*, complainant:users!complaints_complainant_id_fkey(full_name), '
          'against:users!complaints_against_id_fkey(full_name), '
          'complaint_evidence(*), complaint_responses(*), appeals(*)',
        )
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map((e) => Complaint.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<ComplaintResponse> respondToComplaint({
    required String complaintId,
    required String message,
  }) async {
    final res = await _supabase.rpc('respond_to_complaint', params: {
      'p_complaint_id': complaintId,
      'p_message': message,
    });
    return ComplaintResponse.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<ComplaintAppeal> appealDecision({
    required String complaintId,
    required String reason,
  }) async {
    final res = await _supabase.rpc('appeal_decision', params: {
      'p_complaint_id': complaintId,
      'p_reason': reason,
    });
    return ComplaintAppeal.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Complaint> adminIssueDecision({
    required String complaintId,
    required String decision,
    required String decisionNote,
    String newStatus = 'decision_issued',
  }) async {
    final res = await _supabase.rpc('admin_issue_decision', params: {
      'p_complaint_id': complaintId,
      'p_decision': decision,
      'p_decision_note': decisionNote,
      'p_new_status': newStatus,
    });
    return Complaint.fromJson(Map<String, dynamic>.from(res as Map));
  }
}
