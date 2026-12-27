import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_notification_repository.dart';
import '../data/supabase_notification_repository.dart';
import '../domain/app_notification.dart';
import '../domain/notification_repository.dart';

/// Provides [NotificationRepository] (uses preview repository in Design Preview Mode)
final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewNotificationRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabaseNotificationRepository(supabase);
  } catch (_) {
    // Fallback for widget tests where Supabase is not initialized
    return PreviewNotificationRepository();
  }
});

/// Streams notifications for [userId]
final notificationsStreamProvider =
    StreamProvider.autoDispose.family<List<AppNotification>, String>((ref, userId) {
  final repo = ref.watch(notificationRepositoryProvider);
  return repo.watchNotifications(userId);
});

/// Computes unread notification count for [userId]
final unreadNotificationCountProvider =
    Provider.autoDispose.family<int, String>((ref, userId) {
  final asyncList = ref.watch(notificationsStreamProvider(userId));
  return asyncList.maybeWhen(
    data: (list) => list.where((n) => !n.isRead).length,
    orElse: () => 0,
  );
});
