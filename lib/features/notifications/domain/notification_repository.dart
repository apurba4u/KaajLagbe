import 'app_notification.dart';

/// Contract for fetching and updating user-owned in-app notifications
abstract class NotificationRepository {
  /// Fetches all notifications for [userId] newest-first
  Future<List<AppNotification>> getNotifications(String userId);

  /// Streams real-time notifications for [userId] newest-first
  Stream<List<AppNotification>> watchNotifications(String userId);

  /// Marks a single notification as read
  Future<void> markAsRead(String notificationId);

  /// Marks all unread notifications for [userId] as read
  Future<void> markAllAsRead(String userId);
}
