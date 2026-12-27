import 'labour_skill.dart';

/// Read-only search result returned by `public.search_labours` RPC
class LabourSearchResult {
  final String labourId;
  final String fullName;
  final String? avatarUrl;
  final String serviceArea;
  final double expectedWage;
  final String availability;
  final String experience;
  final List<LabourSkill> skills;

  const LabourSearchResult({
    required this.labourId,
    required this.fullName,
    this.avatarUrl,
    required this.serviceArea,
    required this.expectedWage,
    required this.availability,
    required this.experience,
    required this.skills,
  });

  factory LabourSearchResult.fromJson(Map<String, dynamic> json) {
    final rawSkills = (json['skills'] as List?) ?? const [];
    final labourId = json['labour_id'] as String;
    final parsedSkills = rawSkills.map((item) {
      final m = Map<String, dynamic>.from(item as Map);
      return LabourSkill(
        id: '${labourId}_${m['skill_id']}',
        labourId: labourId,
        skillId: m['skill_id'] as String,
        skillName: m['skill_name'] as String?,
        skillNameBn: m['skill_name_bn'] as String?,
        score: (m['score'] as num?)?.toDouble() ?? 0.0,
        badgeActive: m['badge_active'] as bool? ?? false,
        createdAt: DateTime.now(),
      );
    }).toList();

    return LabourSearchResult(
      labourId: labourId,
      fullName: (json['full_name'] as String?) ?? 'Worker',
      avatarUrl: json['avatar_url'] as String?,
      serviceArea: (json['service_area'] as String?) ?? '',
      expectedWage: (json['expected_wage'] as num?)?.toDouble() ?? 0.0,
      availability: (json['availability'] as String?) ?? '',
      experience: (json['experience'] as String?) ?? '',
      skills: parsedSkills,
    );
  }
}

/// Filter parameters for `search_labours` RPC
class LabourSearchQuery {
  final String? skill;
  final String? area;
  final double? maxWage;
  final double? minScore;
  final bool onlyVerified;

  const LabourSearchQuery({
    this.skill,
    this.area,
    this.maxWage,
    this.minScore,
    this.onlyVerified = false,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LabourSearchQuery &&
        other.skill == skill &&
        other.area == area &&
        other.maxWage == maxWage &&
        other.minScore == minScore &&
        other.onlyVerified == onlyVerified;
  }

  @override
  int get hashCode => Object.hash(skill, area, maxWage, minScore, onlyVerified);
}
