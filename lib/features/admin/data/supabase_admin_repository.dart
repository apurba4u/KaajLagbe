import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/admin_repository.dart';

/// Supabase-backed implementation of [AdminRepository]
class SupabaseAdminRepository implements AdminRepository {
  final SupabaseClient _supabase;

  SupabaseAdminRepository(this._supabase);

  @override
  Future<AdminOverviewStats> getOverviewStats() async {
    final usersData = await _supabase.from('users').select('id, role');
    final usersList = List<Map<String, dynamic>>.from(usersData);

    final totalUsers = usersList.length;
    final totalLabours = usersList.where((u) => u['role'] == 'labour').length;
    final totalCustomers = usersList.where((u) => u['role'] == 'customer').length;

    final pendingData = await _supabase
        .from('identity_verifications')
        .select('id')
        .eq('status', 'pending');
    final pendingCount = (pendingData as List).length;

    final recentData = await _supabase
        .from('identity_verifications')
        .select('*, users!identity_verifications_user_id_fkey(full_name, phone, role)')
        .order('created_at', ascending: false)
        .limit(10);

    final recent = List<Map<String, dynamic>>.from(recentData)
        .map(AdminVerificationItem.fromJson)
        .toList();

    return AdminOverviewStats(
      pendingVerifications: pendingCount,
      totalUsers: totalUsers,
      totalLabours: totalLabours,
      totalCustomers: totalCustomers,
      recentVerifications: recent,
    );
  }

  @override
  Future<List<AdminVerificationItem>> getPendingVerifications() async {
    final data = await _supabase
        .from('identity_verifications')
        .select('*, users!identity_verifications_user_id_fkey(full_name, phone, role)')
        .eq('status', 'pending')
        .order('created_at', ascending: true);

    return List<Map<String, dynamic>>.from(data)
        .map(AdminVerificationItem.fromJson)
        .toList();
  }

  @override
  Future<String?> createSignedDocumentUrl(String path) async {
    if (path.trim().isEmpty) return null;
    try {
      // Short-expiry (5 minutes = 300s) signed URL for private bucket
      final signedUrl = await _supabase.storage
          .from('identity-documents')
          .createSignedUrl(path, 300);
      return signedUrl;
    } catch (_) {
      // Demo seed paths (e.g. demo/nid_nasir_front.jpg) may not exist in storage
      return null;
    }
  }

  @override
  Future<void> reviewVerification({
    required String verificationId,
    required String status,
    String? rejectionReason,
  }) async {
    if (status == 'rejected' &&
        (rejectionReason == null || rejectionReason.trim().isEmpty)) {
      throw ArgumentError('Rejection reason is required when rejecting.');
    }

    await _supabase.rpc(
      'review_identity_verification',
      params: {
        'p_verification_id': verificationId,
        'p_status': status,
        'p_rejection_reason': rejectionReason?.trim(),
      },
    );
  }
}
