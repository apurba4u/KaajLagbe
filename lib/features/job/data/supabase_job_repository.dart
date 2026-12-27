import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/job_post.dart';
import '../domain/job_repository.dart';

/// Supabase-backed implementation of [JobRepository]
class SupabaseJobRepository implements JobRepository {
  final SupabaseClient _supabase;

  SupabaseJobRepository(this._supabase);

  @override
  Future<List<JobPost>> getMyJobs(String customerId) async {
    final data = await _supabase
        .from('jobs')
        .select('*, skills(name, name_bn)')
        .eq('customer_id', customerId)
        .order('created_at', ascending: false);

    return List<Map<String, dynamic>>.from(data)
        .map(JobPost.fromJson)
        .toList();
  }

  @override
  Future<List<JobPost>> getOpenJobs() async {
    final data = await _supabase
        .from('jobs')
        .select('*, skills(name, name_bn)')
        .eq('status', 'open')
        .order('created_at', ascending: false);

    return List<Map<String, dynamic>>.from(data)
        .map(JobPost.fromJson)
        .toList();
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
    final dateStr = workDate.toIso8601String().split('T').first;
    final inserted = await _supabase
        .from('jobs')
        .insert({
          'customer_id': customerId,
          'title': title.trim(),
          'description': description?.trim(),
          'skill_id': skillId,
          'location': location.trim(),
          'work_date': dateStr,
          'start_time': startTime,
          'end_time': endTime,
          'budget': budget,
          'instructions': instructions?.trim(),
          'status': 'open',
        })
        .select('*, skills(name, name_bn)')
        .single();

    return JobPost.fromJson(inserted);
  }

  @override
  Future<void> cancelJob(String jobId) async {
    await _supabase
        .from('jobs')
        .update({'status': 'cancelled'})
        .eq('id', jobId);
  }
}
