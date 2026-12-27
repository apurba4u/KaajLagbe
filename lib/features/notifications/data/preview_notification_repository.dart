import 'dart:async';
import '../domain/app_notification.dart';
import '../domain/notification_repository.dart';

/// In-memory preview implementation of [NotificationRepository]
class PreviewNotificationRepository implements NotificationRepository {
  final _controller = StreamController<List<AppNotification>>.broadcast();
  final List<AppNotification> _items = [
    AppNotification(
      id: 'notif-1',
      userId: '00000000-0000-0000-0000-000000000005',
      title: 'পরিচয় যাচাইকরণ সফল হয়েছে / Identity Verified',
      body: 'আপনার জাতীয় পরিচয়পত্র সফলভাবে অনুমোদিত হয়েছে। এখন আপনি কাজ শুরু করতে পারবেন।',
      type: 'identity_verification_approved',
      isRead: false,
      data: const {'status': 'approved'},
      createdAt: DateTime.now().subtract(const Duration(minutes: 15)),
    ),
    AppNotification(
      id: 'notif-2',
      userId: '00000000-0000-0000-0000-000000000001',
      title: 'নতুন বুকিং নিশ্চিত / Booking Confirmed',
      body: 'করিম মিঞা আপনার বুকিং গ্রহণ করেছেন।',
      type: 'booking_confirmed',
      isRead: true,
      data: const {},
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
  ];

  @override
  Future<List<AppNotification>> getNotifications(String userId) async {
    return List.unmodifiable(_items);
  }

  @override
  Stream<List<AppNotification>> watchNotifications(String userId) async* {
    yield List.unmodifiable(_items);
    yield* _controller.stream;
  }

  @override
  Future<void> markAsRead(String notificationId) async {
    final idx = _items.indexWhere((n) => n.id == notificationId);
    if (idx != -1) {
      _items[idx] = _items[idx].copyWith(isRead: true);
      _controller.add(List.unmodifiable(_items));
    }
  }

  @override
  Future<void> markAllAsRead(String userId) async {
    for (int i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(isRead: true);
    }
    _controller.add(List.unmodifiable(_items));
  }
}
