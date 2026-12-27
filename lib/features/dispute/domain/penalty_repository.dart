import 'penalty.dart';

/// Contract for penalty management, suspension auto-lift, and appeals.
abstract class PenaltyRepository {
  Future<List<Penalty>> getMyPenalties();

  Future<List<Penalty>> getAllPenaltiesForAdmin();

  Future<Penalty> applyPenalty({
    required String complaintId,
    required String userId,
    required String penaltyType,
    required String reason,
    int durationDays = 7,
    String? evidenceRef,
  });

  Future<Penalty> liftPenalty({
    required String penaltyId,
    required String reason,
  });

  Future<Penalty> appealPenalty({
    required String penaltyId,
    required String reason,
  });

  Future<Penalty> reviewPenaltyAppeal({
    required String penaltyId,
    required bool approve,
    required String note,
  });

  Future<String> refreshMyAccountStatus();
}
