import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_dispute_repository.dart';
import '../data/supabase_dispute_repository.dart';
import '../domain/complaint.dart';
import '../domain/dispute_repository.dart';

/// Provides [DisputeRepository] (uses preview data in Design Preview Mode).
final disputeRepositoryProvider = Provider<DisputeRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewDisputeRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabaseDisputeRepository(supabase);
  } catch (_) {
    return PreviewDisputeRepository();
  }
});

/// Fetches complaints involving the current user.
final myComplaintsProvider = FutureProvider.autoDispose<List<Complaint>>((ref) async {
  final repo = ref.watch(disputeRepositoryProvider);
  return repo.getMyComplaints();
});

/// Fetches all complaints for the Admin Complaints Desk.
final adminComplaintsProvider = FutureProvider.autoDispose<List<Complaint>>((ref) async {
  final repo = ref.watch(disputeRepositoryProvider);
  return repo.getAllComplaintsForAdmin();
});
