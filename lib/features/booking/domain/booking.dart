/// Domain model for a customer-labour booking.
class Booking {
  final String id;
  final String? jobId;
  final String customerId;
  final String labourId;
  final String? skillId;
  final DateTime workDate;
  final String startTime;
  final String endTime;
  final double wage;
  final String? agreedTerms;
  final bool customerAgreed;
  final bool labourAgreed;
  final String status;
  final DateTime createdAt;
  final String? customerName;
  final String? labourName;
  final String? skillName;
  final String? skillNameBn;

  const Booking({
    required this.id,
    this.jobId,
    required this.customerId,
    required this.labourId,
    this.skillId,
    required this.workDate,
    required this.startTime,
    required this.endTime,
    required this.wage,
    this.agreedTerms,
    this.customerAgreed = true,
    this.labourAgreed = false,
    required this.status,
    required this.createdAt,
    this.customerName,
    this.labourName,
    this.skillName,
    this.skillNameBn,
  });

  factory Booking.fromJson(Map<String, dynamic> json) {
    final customerMap = json['customer'] as Map<String, dynamic>?;
    final labourMap = json['labour'] as Map<String, dynamic>?;
    final skillMap = json['skills'] as Map<String, dynamic>?;

    return Booking(
      id: json['id'] as String,
      jobId: json['job_id'] as String?,
      customerId: json['customer_id'] as String,
      labourId: json['labour_id'] as String,
      skillId: json['skill_id'] as String?,
      workDate: DateTime.parse(json['work_date'] as String),
      startTime: _normalizeTime(json['start_time'] as String),
      endTime: _normalizeTime(json['end_time'] as String),
      wage: (json['wage'] as num).toDouble(),
      agreedTerms: json['agreed_terms'] as String?,
      customerAgreed: (json['customer_agreed'] as bool?) ?? true,
      labourAgreed: (json['labour_agreed'] as bool?) ?? false,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      customerName: customerMap?['full_name'] as String?,
      labourName: labourMap?['full_name'] as String?,
      skillName: skillMap?['name'] as String?,
      skillNameBn: skillMap?['name_bn'] as String?,
    );
  }

  static String _normalizeTime(String raw) {
    // Converts '09:00:00' -> '09:00'
    final parts = raw.split(':');
    if (parts.length >= 2) {
      return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
    }
    return raw;
  }

  Booking copyWith({
    String? status,
    bool? customerAgreed,
    bool? labourAgreed,
  }) {
    return Booking(
      id: id,
      jobId: jobId,
      customerId: customerId,
      labourId: labourId,
      skillId: skillId,
      workDate: workDate,
      startTime: startTime,
      endTime: endTime,
      wage: wage,
      agreedTerms: agreedTerms,
      customerAgreed: customerAgreed ?? this.customerAgreed,
      labourAgreed: labourAgreed ?? this.labourAgreed,
      status: status ?? this.status,
      createdAt: createdAt,
      customerName: customerName,
      labourName: labourName,
      skillName: skillName,
      skillNameBn: skillNameBn,
    );
  }
}
