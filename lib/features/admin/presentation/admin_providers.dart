import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_admin_repository.dart';
import '../data/supabase_admin_repository.dart';
import '../domain/admin_repository.dart';

/// Provides [AdminRepository] (uses in-memory preview data when DESIGN_PREVIEW=true)
final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewAdminRepository();
  }
  final supabase = ref.watch(supabaseClientProvider);
  return SupabaseAdminRepository(supabase);
});

/// Fetches Admin Overview statistics and recent verifications
final adminOverviewStatsProvider =
    FutureProvider.autoDispose<AdminOverviewStats>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  return repo.getOverviewStats();
});

/// Fetches pending identity verification requests
final pendingVerificationsProvider =
    FutureProvider.autoDispose<List<AdminVerificationItem>>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  return repo.getPendingVerifications();
});

/// Fetches a short-expiry signed URL for a private document storage path
final signedDocUrlProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, path) async {
  final repo = ref.watch(adminRepositoryProvider);
  return repo.createSignedDocumentUrl(path);
});
