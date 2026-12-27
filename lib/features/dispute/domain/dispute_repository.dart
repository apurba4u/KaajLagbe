import 'dart:typed_data';
import 'complaint.dart';

/// Contract for submitting, viewing, responding to, appealing, and deciding complaints.
abstract class DisputeRepository {
  Future<String> uploadEvidence({
    required String userId,
    required String fileName,
    required Uint8List bytes,
  });

  Future<String?> createSignedEvidenceUrl(String filePath);

  Future<Complaint> submitComplaint({
    required String bookingId,
    required String category,
    required String reason,
    List<String> evidencePaths = const [],
  });

  Future<List<Complaint>> getMyComplaints();

  Future<List<Complaint>> getAllComplaintsForAdmin();

  Future<ComplaintResponse> respondToComplaint({
    required String complaintId,
    required String message,
  });

  Future<ComplaintAppeal> appealDecision({
    required String complaintId,
    required String reason,
  });

  Future<Complaint> adminIssueDecision({
    required String complaintId,
    required String decision,
    required String decisionNote,
    String newStatus = 'decision_issued',
  });
}
