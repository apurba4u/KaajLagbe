import '../../preview/domain/preview_data.dart';
import '../domain/admin_repository.dart';

/// In-memory preview implementation of [AdminRepository]
class PreviewAdminRepository implements AdminRepository {
  final List<AdminVerificationItem> _items;

  PreviewAdminRepository()
      : _items = PreviewData.allVerifications.map((v) {
          final user = PreviewData.allPersonas.firstWhere(
            (u) => u.id == v.userId,
            orElse: () => PreviewData.nasirLabour,
          );
          return AdminVerificationItem(
            verification: v,
            userName: user.fullName ?? 'Demo User',
            userPhone: user.phone,
            userRole: user.role.value,
          );
        }).toList();

  @override
  Future<AdminOverviewStats> getOverviewStats() async {
    final users = PreviewData.allPersonas;
    return AdminOverviewStats(
      pendingVerifications:
          _items.where((e) => e.verification.status == 'pending').length,
      totalUsers: users.length,
      totalLabours: users.where((u) => u.role.value == 'labour').length,
      totalCustomers: users.where((u) => u.role.value == 'customer').length,
      recentVerifications: List.unmodifiable(_items),
    );
  }

  @override
  Future<List<AdminVerificationItem>> getPendingVerifications() async {
    return _items.where((e) => e.verification.status == 'pending').toList();
  }

  @override
  Future<String?> createSignedDocumentUrl(String path) async => null;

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

    final idx = _items.indexWhere((e) => e.verification.id == verificationId);
    if (idx == -1) return;
    final old = _items[idx];
    _items[idx] = AdminVerificationItem(
      verification: old.verification.copyWith(
        status: status,
        rejectionReason: rejectionReason?.trim(),
        adminId: PreviewData.adminId,
        reviewedAt: DateTime.now(),
      ),
      userName: old.userName,
      userPhone: old.userPhone,
      userRole: old.userRole,
    );
  }
}
