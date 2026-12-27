import '../../preview/domain/preview_data.dart';
import '../domain/penalty.dart';
import '../domain/penalty_repository.dart';

/// In-memory preview implementation of [PenaltyRepository].
class PreviewPenaltyRepository implements PenaltyRepository {
  final List<Penalty> _penalties = [
    Penalty(
      id: 'preview-penalty-1',
      userId: PreviewData.labour1Id,
      bookingId: 'preview-booking-2',
      complaintId: 'preview-complaint-1',
      decision: 'partial',
      penaltyType: 'temporary_suspension',
      reason: 'Repeated late arrival reported on verified booking.',
      durationDays: 7,
      endsAt: DateTime.now().add(const Duration(days: 7)),
      appealStatus: 'none',
      status: 'active',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      userName: 'Karim Mia',
    ),
  ];

  @override
  Future<List<Penalty>> getMyPenalties() async {
    return List<Penalty>.from(_penalties);
  }

  @override
  Future<List<Penalty>> getAllPenaltiesForAdmin() async {
    return List<Penalty>.from(_penalties);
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
    if (reason.trim().isEmpty) {
      throw Exception('Reason is required to apply a penalty.');
    }
    final created = Penalty(
      id: 'preview-penalty-${DateTime.now().millisecondsSinceEpoch}',
      userId: userId,
      complaintId: complaintId,
      evidenceRef: evidenceRef,
      decision: 'confirmed',
      penaltyType: penaltyType,
      reason: reason.trim(),
      durationDays: penaltyType == 'temporary_suspension' ? durationDays : null,
      endsAt: penaltyType == 'temporary_suspension'
          ? DateTime.now().add(Duration(days: durationDays))
          : null,
      status: 'active',
      createdAt: DateTime.now(),
      userName: 'Karim Mia',
    );
    _penalties.insert(0, created);
    return created;
  }

  @override
  Future<Penalty> liftPenalty({
    required String penaltyId,
    required String reason,
  }) async {
    final idx = _penalties.indexWhere((p) => p.id == penaltyId);
    if (idx == -1) throw Exception('Penalty not found.');
    final updated = _penalties[idx].copyWith(
      status: 'lifted',
      liftReason: reason.trim(),
    );
    _penalties[idx] = updated;
    return updated;
  }

  @override
  Future<Penalty> appealPenalty({
    required String penaltyId,
    required String reason,
  }) async {
    final idx = _penalties.indexWhere((p) => p.id == penaltyId);
    if (idx == -1) throw Exception('Penalty not found.');
    final updated = _penalties[idx].copyWith(
      appealStatus: 'pending',
      appealReason: reason.trim(),
    );
    _penalties[idx] = updated;
    return updated;
  }

  @override
  Future<Penalty> reviewPenaltyAppeal({
    required String penaltyId,
    required bool approve,
    required String note,
  }) async {
    final idx = _penalties.indexWhere((p) => p.id == penaltyId);
    if (idx == -1) throw Exception('Penalty not found.');
    final updated = _penalties[idx].copyWith(
      appealStatus: approve ? 'approved' : 'rejected',
      status: approve ? 'lifted' : _penalties[idx].status,
      liftReason: approve ? note.trim() : null,
    );
    _penalties[idx] = updated;
    return updated;
  }

  @override
  Future<String> refreshMyAccountStatus() async {
    return 'approved';
  }
}
