import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_job_repository.dart';
import '../data/supabase_job_repository.dart';
import '../domain/job_post.dart';
import '../domain/job_repository.dart';

/// Provides [JobRepository] (uses preview data in Design Preview Mode)
final jobRepositoryProvider = Provider<JobRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewJobRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabaseJobRepository(supabase);
  } catch (_) {
    return PreviewJobRepository();
  }
});

/// Fetches jobs posted by [customerId]
final myJobsProvider =
    FutureProvider.autoDispose.family<List<JobPost>, String>((ref, customerId) async {
  final repo = ref.watch(jobRepositoryProvider);
  return repo.getMyJobs(customerId);
});

/// Fetches open jobs for approved labours
final openJobsProvider = FutureProvider.autoDispose<List<JobPost>>((ref) async {
  final repo = ref.watch(jobRepositoryProvider);
  return repo.getOpenJobs();
});
