/// Domain model for an admin-issued penalty or suspension.
class Penalty {
  final String id;
  final String userId;
  final String? bookingId;
  final String complaintId;
  final String? evidenceRef;
  final String decision; // 'partial' | 'confirmed'
  final String penaltyType;
  final String reason;
  final int? durationDays;
  final DateTime? endsAt;
  final String appealStatus; // 'none' | 'pending' | 'approved' | 'rejected'
  final String? appealReason;
  final String status; // 'active' | 'lifted' | 'expired'
  final String? liftReason;
  final DateTime createdAt;
  final String? userName;

  const Penalty({
    required this.id,
    required this.userId,
    this.bookingId,
    required this.complaintId,
    this.evidenceRef,
    required this.decision,
    required this.penaltyType,
    required this.reason,
    this.durationDays,
    this.endsAt,
    this.appealStatus = 'none',
    this.appealReason,
    this.status = 'active',
    this.liftReason,
    required this.createdAt,
    this.userName,
  });

  factory Penalty.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'] as Map<String, dynamic>?;
    return Penalty(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      bookingId: json['booking_id'] as String?,
      complaintId: json['complaint_id'] as String,
      evidenceRef: json['evidence_ref'] as String?,
      decision: json['decision'] as String,
      penaltyType: json['penalty_type'] as String,
      reason: json['reason'] as String,
      durationDays: json['duration_days'] as int?,
      endsAt: json['ends_at'] != null
          ? DateTime.parse(json['ends_at'] as String)
          : null,
      appealStatus: (json['appeal_status'] as String?) ?? 'none',
      appealReason: json['appeal_reason'] as String?,
      status: (json['status'] as String?) ?? 'active',
      liftReason: json['lift_reason'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      userName: userMap?['full_name'] as String?,
    );
  }

  Penalty copyWith({
    String? appealStatus,
    String? appealReason,
    String? status,
    String? liftReason,
  }) {
    return Penalty(
      id: id,
      userId: userId,
      bookingId: bookingId,
      complaintId: complaintId,
      evidenceRef: evidenceRef,
      decision: decision,
      penaltyType: penaltyType,
      reason: reason,
      durationDays: durationDays,
      endsAt: endsAt,
      appealStatus: appealStatus ?? this.appealStatus,
      appealReason: appealReason ?? this.appealReason,
      status: status ?? this.status,
      liftReason: liftReason ?? this.liftReason,
      createdAt: createdAt,
      userName: userName,
    );
  }
}
