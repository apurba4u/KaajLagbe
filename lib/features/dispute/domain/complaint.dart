/// Domain model for a booking complaint / dispute.
class Complaint {
  final String id;
  final String bookingId;
  final String complainantId;
  final String againstId;
  final String category;
  final String reason;
  final String status;
  final String? decision;
  final String? decisionNote;
  final String? decidedBy;
  final DateTime? decidedAt;
  final DateTime createdAt;
  final String? complainantName;
  final String? againstName;
  final List<ComplaintEvidence> evidence;
  final List<ComplaintResponse> responses;
  final List<ComplaintAppeal> appeals;

  const Complaint({
    required this.id,
    required this.bookingId,
    required this.complainantId,
    required this.againstId,
    required this.category,
    required this.reason,
    required this.status,
    this.decision,
    this.decisionNote,
    this.decidedBy,
    this.decidedAt,
    required this.createdAt,
    this.complainantName,
    this.againstName,
    this.evidence = const [],
    this.responses = const [],
    this.appeals = const [],
  });

  factory Complaint.fromJson(Map<String, dynamic> json) {
    final compMap = json['complainant'] as Map<String, dynamic>?;
    final againstMap = json['against'] as Map<String, dynamic>?;
    final evList = (json['complaint_evidence'] as List<dynamic>?) ?? const [];
    final respList = (json['complaint_responses'] as List<dynamic>?) ?? const [];
    final appList = (json['appeals'] as List<dynamic>?) ?? const [];

    return Complaint(
      id: json['id'] as String,
      bookingId: json['booking_id'] as String,
      complainantId: json['complainant_id'] as String,
      againstId: json['against_id'] as String,
      category: json['category'] as String,
      reason: json['reason'] as String,
      status: json['status'] as String,
      decision: json['decision'] as String?,
      decisionNote: json['decision_note'] as String?,
      decidedBy: json['decided_by'] as String?,
      decidedAt: json['decided_at'] != null
          ? DateTime.parse(json['decided_at'] as String)
          : null,
      createdAt: DateTime.parse(json['created_at'] as String),
      complainantName: compMap?['full_name'] as String?,
      againstName: againstMap?['full_name'] as String?,
      evidence: evList
          .map((e) => ComplaintEvidence.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      responses: respList
          .map((e) => ComplaintResponse.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      appeals: appList
          .map((e) => ComplaintAppeal.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  Complaint copyWith({
    String? status,
    String? decision,
    String? decisionNote,
    String? decidedBy,
    DateTime? decidedAt,
    List<ComplaintResponse>? responses,
    List<ComplaintAppeal>? appeals,
  }) {
    return Complaint(
      id: id,
      bookingId: bookingId,
      complainantId: complainantId,
      againstId: againstId,
      category: category,
      reason: reason,
      status: status ?? this.status,
      decision: decision ?? this.decision,
      decisionNote: decisionNote ?? this.decisionNote,
      decidedBy: decidedBy ?? this.decidedBy,
      decidedAt: decidedAt ?? this.decidedAt,
      createdAt: createdAt,
      complainantName: complainantName,
      againstName: againstName,
      evidence: evidence,
      responses: responses ?? this.responses,
      appeals: appeals ?? this.appeals,
    );
  }
}

class ComplaintEvidence {
  final String id;
  final String complaintId;
  final String uploadedBy;
  final String filePath;
  final String kind;
  final DateTime createdAt;

  const ComplaintEvidence({
    required this.id,
    required this.complaintId,
    required this.uploadedBy,
    required this.filePath,
    required this.kind,
    required this.createdAt,
  });

  factory ComplaintEvidence.fromJson(Map<String, dynamic> json) {
    return ComplaintEvidence(
      id: json['id'] as String,
      complaintId: json['complaint_id'] as String,
      uploadedBy: json['uploaded_by'] as String,
      filePath: json['file_path'] as String,
      kind: (json['kind'] as String?) ?? 'photo',
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class ComplaintResponse {
  final String id;
  final String complaintId;
  final String responderId;
  final String message;
  final DateTime createdAt;

  const ComplaintResponse({
    required this.id,
    required this.complaintId,
    required this.responderId,
    required this.message,
    required this.createdAt,
  });

  factory ComplaintResponse.fromJson(Map<String, dynamic> json) {
    return ComplaintResponse(
      id: json['id'] as String,
      complaintId: json['complaint_id'] as String,
      responderId: json['responder_id'] as String,
      message: json['message'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class ComplaintAppeal {
  final String id;
  final String complaintId;
  final String appellantId;
  final String reason;
  final String status;
  final DateTime createdAt;

  const ComplaintAppeal({
    required this.id,
    required this.complaintId,
    required this.appellantId,
    required this.reason,
    required this.status,
    required this.createdAt,
  });

  factory ComplaintAppeal.fromJson(Map<String, dynamic> json) {
    return ComplaintAppeal(
      id: json['id'] as String,
      complaintId: json['complaint_id'] as String,
      appellantId: json['appellant_id'] as String,
      reason: json['reason'] as String,
      status: (json['status'] as String?) ?? 'pending',
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
