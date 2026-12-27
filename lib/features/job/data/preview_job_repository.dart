import '../../preview/domain/preview_data.dart';
import '../domain/job_post.dart';
import '../domain/job_repository.dart';

/// In-memory preview implementation of [JobRepository]
class PreviewJobRepository implements JobRepository {
  final List<JobPost> _jobs = [
    JobPost(
      id: '10000000-0000-0000-0000-000000000001',
      customerId: PreviewData.customer1Id,
      title: 'Ceiling Fan & Main Switchboard Repair',
      description: 'Living room ceiling fan regulator sparked and main switchboard needs inspection.',
      skillId: 'skill-elec',
      skillName: 'Electrician',
      skillNameBn: 'ইলেকট্রিশিয়ান',
      location: 'Mirpur 10, Dhaka',
      workDate: DateTime.now().add(const Duration(days: 1)),
      startTime: '10:00',
      endTime: '12:00',
      budget: 700,
      instructions: 'Please bring insulated pliers and voltage tester.',
      status: 'open',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
    JobPost(
      id: '10000000-0000-0000-0000-000000000002',
      customerId: PreviewData.customer1Id,
      title: 'Kitchen Sink Pipe Leak Fix',
      description: 'Water leaking under the kitchen sink trap.',
      skillId: 'skill-plumb',
      skillName: 'Plumber',
      skillNameBn: 'প্লাম্বার',
      location: 'Mirpur 11, Dhaka',
      workDate: DateTime.now().add(const Duration(days: 2)),
      startTime: '14:00',
      endTime: '16:00',
      budget: 550,
      instructions: 'Ring bell on 3rd floor.',
      status: 'open',
      createdAt: DateTime.now().subtract(const Duration(hours: 5)),
    ),
  ];

  @override
  Future<List<JobPost>> getMyJobs(String customerId) async {
    return _jobs.where((j) => j.customerId == customerId).toList();
  }

  @override
  Future<List<JobPost>> getOpenJobs() async {
    return _jobs.where((j) => j.status == 'open').toList();
  }

  @override
  Future<JobPost> createJob({
    required String customerId,
    required String title,
    String? description,
    required String skillId,
    required String location,
    required DateTime workDate,
    required String startTime,
    required String endTime,
    required double budget,
    String? instructions,
  }) async {
    final skill = PreviewData.platformSkills.firstWhere(
      (s) => s.id == skillId,
      orElse: () => PreviewData.platformSkills.first,
    );
    final created = JobPost(
      id: 'job-${DateTime.now().millisecondsSinceEpoch}',
      customerId: customerId,
      title: title.trim(),
      description: description?.trim(),
      skillId: skillId,
      skillName: skill.name,
      skillNameBn: skill.nameBn,
      location: location.trim(),
      workDate: workDate,
      startTime: startTime,
      endTime: endTime,
      budget: budget,
      instructions: instructions?.trim(),
      status: 'open',
      createdAt: DateTime.now(),
    );
    _jobs.insert(0, created);
    return created;
  }

  @override
  Future<void> cancelJob(String jobId) async {
    final idx = _jobs.indexWhere((j) => j.id == jobId);
    if (idx != -1) {
      _jobs[idx] = _jobs[idx].copyWith(status: 'cancelled');
    }
  }
}
