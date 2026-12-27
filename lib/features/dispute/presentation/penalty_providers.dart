import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_penalty_repository.dart';
import '../data/supabase_penalty_repository.dart';
import '../domain/penalty.dart';
import '../domain/penalty_repository.dart';

/// Provides [PenaltyRepository] (uses preview data in Design Preview Mode).
final penaltyRepositoryProvider = Provider<PenaltyRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewPenaltyRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabasePenaltyRepository(supabase);
  } catch (_) {
    return PreviewPenaltyRepository();
  }
});

/// Fetches penalties for the currently signed-in user.
final myPenaltiesProvider = FutureProvider.autoDispose<List<Penalty>>((ref) async {
  final repo = ref.watch(penaltyRepositoryProvider);
  return repo.getMyPenalties();
});

/// Fetches all penalties for the Admin Penalties Desk.
final adminPenaltiesProvider = FutureProvider.autoDispose<List<Penalty>>((ref) async {
  final repo = ref.watch(penaltyRepositoryProvider);
  return repo.getAllPenaltiesForAdmin();
});
