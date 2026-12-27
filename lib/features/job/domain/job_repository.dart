import 'job_post.dart';

/// Contract for posting, listing, and managing customer jobs in `public.jobs`
abstract class JobRepository {
  /// Fetches jobs created by [customerId] newest-first
  Future<List<JobPost>> getMyJobs(String customerId);

  /// Fetches open jobs for approved labours
  Future<List<JobPost>> getOpenJobs();

  /// Creates a new job post (RLS enforces approved customer)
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
  });

  /// Cancels an open job owned by the customer
  Future<void> cancelJob(String jobId);
}
