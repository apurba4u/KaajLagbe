import 'dart:typed_data';
import '../../preview/domain/preview_data.dart';
import '../domain/complaint.dart';
import '../domain/dispute_repository.dart';

/// In-memory preview implementation of [DisputeRepository].
class PreviewDisputeRepository implements DisputeRepository {
  final List<Complaint> _complaints = [
    Complaint(
      id: 'preview-complaint-1',
      bookingId: 'preview-booking-2',
      complainantId: PreviewData.customer1Id,
      againstId: PreviewData.labour1Id,
      category: 'poor_quality',
      reason: 'Switchboard wiring was left loose after work.',
      status: 'under_review',
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      complainantName: 'Rahim Uddin',
      againstName: 'Karim Mia',
      evidence: [
        ComplaintEvidence(
          id: 'ev-1',
          complaintId: 'preview-complaint-1',
          uploadedBy: PreviewData.customer1Id,
          filePath: 'preview/switchboard_photo.jpg',
          kind: 'photo',
          createdAt: DateTime.now().subtract(const Duration(hours: 3)),
        ),
      ],
      responses: [
        ComplaintResponse(
          id: 'resp-1',
          complaintId: 'preview-complaint-1',
          responderId: PreviewData.labour1Id,
          message: 'I can return tomorrow morning to tighten the faceplate.',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      ],
    ),
  ];

  @override
  Future<String> uploadEvidence({
    required String userId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    return '$userId/preview_${DateTime.now().millisecondsSinceEpoch}_$fileName';
  }

  @override
  Future<String?> createSignedEvidenceUrl(String filePath) async {
    return 'https://preview.kaajlagbe.local/$filePath';
  }

  @override
  Future<Complaint> submitComplaint({
    required String bookingId,
    required String category,
    required String reason,
    List<String> evidencePaths = const [],
  }) async {
    if (reason.trim().isEmpty) {
      throw Exception('Reason is required to file a complaint.');
    }
    final created = Complaint(
      id: 'preview-complaint-${DateTime.now().millisecondsSinceEpoch}',
      bookingId: bookingId,
      complainantId: PreviewData.customer1Id,
      againstId: PreviewData.labour1Id,
      category: category,
      reason: reason.trim(),
      status: 'submitted',
      createdAt: DateTime.now(),
      complainantName: 'Rahim Uddin',
      againstName: 'Karim Mia',
      evidence: [
        for (final p in evidencePaths)
          ComplaintEvidence(
            id: 'ev-${DateTime.now().millisecondsSinceEpoch}',
            complaintId: 'preview',
            uploadedBy: PreviewData.customer1Id,
            filePath: p,
            kind: 'photo',
            createdAt: DateTime.now(),
          ),
      ],
    );
    _complaints.insert(0, created);
    return created;
  }

  @override
  Future<List<Complaint>> getMyComplaints() async {
    return List<Complaint>.from(_complaints);
  }

  @override
  Future<List<Complaint>> getAllComplaintsForAdmin() async {
    return List<Complaint>.from(_complaints);
  }

  @override
  Future<ComplaintResponse> respondToComplaint({
    required String complaintId,
    required String message,
  }) async {
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) throw Exception('Complaint not found.');
    final resp = ComplaintResponse(
      id: 'resp-${DateTime.now().millisecondsSinceEpoch}',
      complaintId: complaintId,
      responderId: PreviewData.labour1Id,
      message: message.trim(),
      createdAt: DateTime.now(),
    );
    final updated = _complaints[idx].copyWith(
      status: _complaints[idx].status == 'submitted' ? 'under_review' : null,
      responses: [..._complaints[idx].responses, resp],
    );
    _complaints[idx] = updated;
    return resp;
  }

  @override
  Future<ComplaintAppeal> appealDecision({
    required String complaintId,
    required String reason,
  }) async {
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) throw Exception('Complaint not found.');
    if (_complaints[idx].status != 'decision_issued') {
      throw Exception('Invalid status: Only issued decisions can be appealed.');
    }
    final appeal = ComplaintAppeal(
      id: 'app-${DateTime.now().millisecondsSinceEpoch}',
      complaintId: complaintId,
      appellantId: PreviewData.customer1Id,
      reason: reason.trim(),
      status: 'pending',
      createdAt: DateTime.now(),
    );
    _complaints[idx] = _complaints[idx].copyWith(
      status: 'appealed',
      appeals: [..._complaints[idx].appeals, appeal],
    );
    return appeal;
  }

  @override
  Future<Complaint> adminIssueDecision({
    required String complaintId,
    required String decision,
    required String decisionNote,
    String newStatus = 'decision_issued',
  }) async {
    final idx = _complaints.indexWhere((c) => c.id == complaintId);
    if (idx == -1) throw Exception('Complaint not found.');
    if (decisionNote.trim().isEmpty) {
      throw Exception('Decision note is required.');
    }
    final updated = _complaints[idx].copyWith(
      decision: decision,
      decisionNote: decisionNote.trim(),
      decidedBy: 'preview-admin',
      decidedAt: DateTime.now(),
      status: newStatus,
    );
    _complaints[idx] = updated;
    return updated;
  }
}
