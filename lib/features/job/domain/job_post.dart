/// Represents a job posting record in `public.jobs`
class JobPost {
  final String id;
  final String customerId;
  final String title;
  final String? description;
  final String skillId;
  final String? skillName;
  final String? skillNameBn;
  final String location;
  final DateTime workDate;
  final String startTime;
  final String endTime;
  final double budget;
  final String? instructions;
  final String status; // 'open', 'booked', 'cancelled'
  final DateTime createdAt;

  const JobPost({
    required this.id,
    required this.customerId,
    required this.title,
    this.description,
    required this.skillId,
    this.skillName,
    this.skillNameBn,
    required this.location,
    required this.workDate,
    required this.startTime,
    required this.endTime,
    required this.budget,
    this.instructions,
    required this.status,
    required this.createdAt,
  });

  factory JobPost.fromJson(Map<String, dynamic> json) {
    final skillMap = json['skills'] as Map<String, dynamic>?;
    return JobPost(
      id: json['id'] as String,
      customerId: json['customer_id'] as String,
      title: json['title'] as String? ?? '',
      description: json['description'] as String?,
      skillId: json['skill_id'] as String,
      skillName: skillMap?['name'] as String?,
      skillNameBn: skillMap?['name_bn'] as String?,
      location: json['location'] as String? ?? '',
      workDate: json['work_date'] != null
          ? DateTime.parse(json['work_date'] as String)
          : DateTime.now(),
      startTime: json['start_time'] as String? ?? '09:00',
      endTime: json['end_time'] as String? ?? '12:00',
      budget: (json['budget'] as num?)?.toDouble() ?? 0.0,
      instructions: json['instructions'] as String?,
      status: json['status'] as String? ?? 'open',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
    );
  }

  JobPost copyWith({String? status}) {
    return JobPost(
      id: id,
      customerId: customerId,
      title: title,
      description: description,
      skillId: skillId,
      skillName: skillName,
      skillNameBn: skillNameBn,
      location: location,
      workDate: workDate,
      startTime: startTime,
      endTime: endTime,
      budget: budget,
      instructions: instructions,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }
}
