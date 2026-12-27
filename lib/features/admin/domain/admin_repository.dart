import '../../verification/domain/identity_verification.dart';

/// Enriched verification record with applicant profile metadata for Admin review
class AdminVerificationItem {
  final IdentityVerification verification;
  final String userName;
  final String? userPhone;
  final String userRole;

  const AdminVerificationItem({
    required this.verification,
    required this.userName,
    this.userPhone,
    required this.userRole,
  });

  factory AdminVerificationItem.fromJson(Map<String, dynamic> json) {
    final userMap = json['users'] as Map<String, dynamic>?;
    return AdminVerificationItem(
      verification: IdentityVerification.fromJson(json),
      userName: (userMap?['full_name'] as String?)?.trim().isNotEmpty == true
          ? userMap!['full_name'] as String
          : 'Unknown User',
      userPhone: userMap?['phone'] as String?,
      userRole: userMap?['role'] as String? ?? 'customer',
    );
  }
}

/// Aggregated metrics for the Admin Overview dashboard
class AdminOverviewStats {
  final int pendingVerifications;
  final int totalUsers;
  final int totalLabours;
  final int totalCustomers;
  final List<AdminVerificationItem> recentVerifications;

  const AdminOverviewStats({
    required this.pendingVerifications,
    required this.totalUsers,
    required this.totalLabours,
    required this.totalCustomers,
    required this.recentVerifications,
  });
}

/// Contract for Admin Web operations
abstract class AdminRepository {
  /// Fetches platform overview counts and recent verification records
  Future<AdminOverviewStats> getOverviewStats();

  /// Fetches all pending identity verification requests ordered oldest-first
  Future<List<AdminVerificationItem>> getPendingVerifications();

  /// Generates a short-expiry signed URL for a private 'identity-documents' object.
  /// Returns null if the file does not exist in storage.
  Future<String?> createSignedDocumentUrl(String path);

  /// Calls the `review_identity_verification` security definer RPC.
  Future<void> reviewVerification({
    required String verificationId,
    required String status,
    String? rejectionReason,
  });
}
