import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/features/admin/domain/admin_repository.dart';
import 'package:kaajlagbe/features/admin/presentation/admin_providers.dart';
import 'package:kaajlagbe/features/admin/presentation/screens/admin_verification_desk_screen.dart';
import 'package:kaajlagbe/features/admin/presentation/screens/admin_web_shell.dart';
import 'package:kaajlagbe/features/auth/domain/auth_repository.dart';
import 'package:kaajlagbe/features/auth/domain/user_profile.dart';
import 'package:kaajlagbe/features/auth/presentation/auth_providers.dart';
import 'package:kaajlagbe/features/verification/domain/identity_verification.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late MockAuthRepository mockAuthRepo;
  late MockAdminRepository mockAdminRepo;

  final now = DateTime(2026, 11, 17, 12, 0);

  final sampleVerification = IdentityVerification(
    id: 'verif-1',
    userId: 'user-nasir',
    documentType: 'nid',
    documentNumber: '19958291024',
    frontPath: 'demo/nid_nasir_front.jpg',
    backPath: 'demo/nid_nasir_back.jpg',
    selfiePath: 'demo/nid_nasir_selfie.jpg',
    status: 'pending',
    createdAt: now,
  );

  final sampleItem = AdminVerificationItem(
    verification: sampleVerification,
    userName: 'Nasir Ahmed',
    userPhone: '+8801800000003',
    userRole: 'labour',
  );

  setUp(() {
    mockAuthRepo = MockAuthRepository();
    mockAdminRepo = MockAdminRepository();
    when(() => mockAuthRepo.signOut()).thenAnswer((_) async {});
    when(() => mockAdminRepo.getOverviewStats()).thenAnswer(
      (_) async => AdminOverviewStats(
        pendingVerifications: 1,
        totalUsers: 6,
        totalLabours: 3,
        totalCustomers: 2,
        recentVerifications: [sampleItem],
      ),
    );
    when(() => mockAdminRepo.getPendingVerifications())
        .thenAnswer((_) async => [sampleItem]);
    when(() => mockAdminRepo.createSignedDocumentUrl(any()))
        .thenAnswer((_) async => null);
    when(
      () => mockAdminRepo.reviewVerification(
        verificationId: any(named: 'verificationId'),
        status: any(named: 'status'),
        rejectionReason: any(named: 'rejectionReason'),
      ),
    ).thenAnswer((_) async {});
  });

  Widget wrapWithApp(Widget child, {List<Override> overrides = const []}) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(mockAuthRepo),
        adminRepositoryProvider.overrideWithValue(mockAdminRepo),
        ...overrides,
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: child,
      ),
    );
  }

  group('Admin Web Portal & Verification Desk Tests', () {
    testWidgets('Non-admin user sees Access Denied and is signed out', (tester) async {
      final nonAdminUser = User(
        id: 'user-rahim',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: now.toIso8601String(),
      );
      final nonAdminProfile = UserProfile(
        id: 'user-rahim',
        phone: '+8801700000001',
        fullName: 'Rahim Uddin',
        role: UserRole.customer,
        accountStatus: AccountStatus.approved,
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        wrapWithApp(
          const AdminAuthGate(),
          overrides: [
            currentAuthUserProvider.overrideWithValue(nonAdminUser),
            currentUserProfileProvider.overrideWith((ref) => Stream.value(nonAdminProfile)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access Denied'), findsOneWidget);
      verify(() => mockAuthRepo.signOut()).called(1);
    });

    testWidgets('Admin user sees AdminWebShell with Overview counts', (tester) async {
      final adminUser = User(
        id: 'user-admin',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: now.toIso8601String(),
      );
      final adminProfile = UserProfile(
        id: 'user-admin',
        phone: '+8801900000001',
        fullName: 'KaajLagbe Admin',
        role: UserRole.admin,
        accountStatus: AccountStatus.approved,
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        wrapWithApp(
          const AdminAuthGate(),
          overrides: [
            currentAuthUserProvider.overrideWithValue(adminUser),
            currentUserProfileProvider.overrideWith((ref) => Stream.value(adminProfile)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('KaajLagbe Admin Portal'), findsOneWidget);
      expect(find.text('Pending Verifications'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('Reject requires a non-empty reason and approves cleanly', (tester) async {
      await tester.pumpWidget(wrapWithApp(const AdminVerificationDeskScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Nasir Ahmed (labour)'), findsOneWidget);
      expect(find.text('File not found in storage'), findsWidgets);

      // Tap Reject
      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();

      // Tap Confirm Reject with empty text -> validation error, RPC NOT called
      await tester.tap(find.byKey(const Key('confirm_reject_button')));
      await tester.pumpAndSettle();

      expect(find.text('Rejection reason is required.'), findsOneWidget);
      verifyNever(
        () => mockAdminRepo.reviewVerification(
          verificationId: any(named: 'verificationId'),
          status: any(named: 'status'),
          rejectionReason: any(named: 'rejectionReason'),
        ),
      );

      // Enter valid reason and confirm
      await tester.enterText(
        find.byKey(const Key('reject_reason_field')),
        'Blurry NID photo',
      );
      await tester.tap(find.byKey(const Key('confirm_reject_button')));
      await tester.pumpAndSettle();

      verify(
        () => mockAdminRepo.reviewVerification(
          verificationId: 'verif-1',
          status: 'rejected',
          rejectionReason: 'Blurry NID photo',
        ),
      ).called(1);

      // Tap Approve
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();

      verify(
        () => mockAdminRepo.reviewVerification(
          verificationId: 'verif-1',
          status: 'approved',
          rejectionReason: null,
        ),
      ).called(1);
    });
  });
}
