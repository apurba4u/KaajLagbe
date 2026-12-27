import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/config/env_config.dart';
import 'package:kaajlagbe/features/notifications/data/notification_service.dart';
import 'package:kaajlagbe/features/notifications/domain/app_notification.dart';
import 'package:kaajlagbe/features/notifications/domain/notification_repository.dart';
import 'package:kaajlagbe/features/notifications/presentation/notification_providers.dart';
import 'package:kaajlagbe/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:kaajlagbe/features/notifications/presentation/widgets/notification_bell_button.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationRepository extends Mock implements NotificationRepository {}

void main() {
  late MockNotificationRepository mockRepo;

  final now = DateTime(2026, 11, 17, 12, 0);
  final sampleNotifications = [
    AppNotification(
      id: 'n-1',
      userId: 'u-nasir',
      title: 'পরিচয় যাচাইকরণ সফল হয়েছে / Identity Verified',
      body: 'আপনার জাতীয় পরিচয়পত্র সফলভাবে অনুমোদিত হয়েছে।',
      type: 'identity_verification_approved',
      isRead: false,
      data: const {'status': 'approved'},
      createdAt: now,
    ),
    AppNotification(
      id: 'n-2',
      userId: 'u-nasir',
      title: 'Welcome to KaajLagbe',
      body: 'Complete your profile to start receiving bookings.',
      type: 'general',
      isRead: true,
      data: const {},
      createdAt: now.subtract(const Duration(hours: 1)),
    ),
  ];

  setUp(() {
    mockRepo = MockNotificationRepository();
    when(() => mockRepo.watchNotifications('u-nasir'))
        .thenAnswer((_) => Stream.value(sampleNotifications));
    when(() => mockRepo.markAsRead(any())).thenAnswer((_) async {});
    when(() => mockRepo.markAllAsRead(any())).thenAnswer((_) async {});
  });

  Widget wrap(Widget child, {Locale locale = const Locale('en')}) {
    return ProviderScope(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(mockRepo),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: child,
      ),
    );
  }

  group('In-App Notifications Tests', () {
    testWidgets('Bell button shows unread count badge in English and Bangla and opens list',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          Scaffold(
            appBar: AppBar(
              actions: const [NotificationBellButton(userId: 'u-nasir')],
            ),
          ),
          locale: const Locale('bn'),
        ),
      );
      await tester.pumpAndSettle();

      // 1 unread in Bangla = ১
      expect(find.byKey(const Key('notification_unread_badge')), findsOneWidget);
      expect(find.text('১'), findsOneWidget);

      await tester.tap(find.byKey(const Key('notification_bell_button')));
      await tester.pumpAndSettle();

      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(find.textContaining('Identity Verified'), findsOneWidget);
    });

    testWidgets('Tapping unread notification marks it as read and Mark all read works',
        (tester) async {
      await tester.pumpWidget(wrap(const NotificationsScreen(userId: 'u-nasir')));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Identity Verified'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.markAsRead('n-1')).called(1);

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.markAllAsRead('u-nasir')).called(1);
    });

    testWidgets('Does not overflow at 320x640 with textScaler 1.3 in Bangla',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrap(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: NotificationsScreen(userId: 'u-nasir'),
          ),
          locale: const Locale('bn'),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    test('NotificationService safely no-ops when FCM_ENABLED=false', () async {
      EnvConfig.testFcmEnabledOverride = false;
      addTearDown(() => EnvConfig.testFcmEnabledOverride = null);

      final initialized = await NotificationService.instance.initializeSafely();
      expect(initialized, isFalse);
      expect(NotificationService.instance.isInitialized, isFalse);
    });
  });
}
