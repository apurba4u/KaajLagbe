import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/features/admin/presentation/screens/admin_penalties_desk_screen.dart';
import 'package:kaajlagbe/features/auth/presentation/screens/account_status_screen.dart';
import 'package:kaajlagbe/features/dispute/data/preview_penalty_repository.dart';
import 'package:kaajlagbe/features/dispute/domain/penalty.dart';
import 'package:kaajlagbe/features/dispute/presentation/penalty_providers.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';

Widget _wrapWithLocale(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: child,
  );
}

void main() {
  group('PreviewPenaltyRepository Unit Tests', () {
    test('Requires non-empty reason when applying penalty', () async {
      final repo = PreviewPenaltyRepository();
      expect(
        () => repo.applyPenalty(
          complaintId: 'c1',
          userId: 'u1',
          penaltyType: 'temporary_suspension',
          reason: '   ',
        ),
        throwsException,
      );
    });

    test('Appeal and lift update penalty status cleanly', () async {
      final repo = PreviewPenaltyRepository();
      final list = await repo.getMyPenalties();
      expect(list, isNotEmpty);
      final target = list.first;

      final appealed = await repo.appealPenalty(
        penaltyId: target.id,
        reason: 'Traffic delay with proof',
      );
      expect(appealed.appealStatus, 'pending');
      expect(appealed.appealReason, 'Traffic delay with proof');

      final lifted = await repo.liftPenalty(
        penaltyId: target.id,
        reason: 'Appeal accepted',
      );
      expect(lifted.status, 'lifted');
      expect(lifted.liftReason, 'Appeal accepted');
    });
  });

  group('AccountStatusScreen Penalty & Appeal Widget Tests', () {
    testWidgets(
      'Suspended user sees suspension reason, end date, and Appeal button; submitting appeal calls repository',
      (tester) async {
        final fakeRepo = PreviewPenaltyRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              penaltyRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: _wrapWithLocale(
              const AccountStatusScreen(status: AccountStatus.suspended),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Repeated late arrival reported on verified booking.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('appeal_penalty_button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('appeal_penalty_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('penalty_appeal_reason_field')),
          'I informed the customer beforehand.',
        );
        await tester.tap(find.byKey(const Key('submit_penalty_appeal_btn')));
        await tester.pumpAndSettle();

        final updated = await fakeRepo.getMyPenalties();
        expect(updated.first.appealStatus, 'pending');
        expect(
          updated.first.appealReason,
          'I informed the customer beforehand.',
        );
      },
    );

    testWidgets(
      'AccountStatusScreen suspended does not overflow at 320x640 with textScaler 1.3 in Bangla',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              penaltyRepositoryProvider
                  .overrideWithValue(PreviewPenaltyRepository()),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.3),
              ),
              child: _wrapWithLocale(
                const AccountStatusScreen(status: AccountStatus.suspended),
                locale: const Locale('bn'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('appeal_penalty_button')), findsOneWidget);
      },
    );
  });

  group('AdminPenaltiesDeskScreen Widget Tests', () {
    testWidgets(
      'Renders active penalty and pending appeal actions without overflow at 320px',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final appealedPenalty = Penalty(
          id: 'p-1',
          userId: 'u-1',
          complaintId: 'c-1',
          decision: 'confirmed',
          penaltyType: 'temporary_suspension',
          reason: 'No show after confirmation',
          durationDays: 7,
          endsAt: DateTime.now().add(const Duration(days: 7)),
          appealStatus: 'pending',
          appealReason: 'Medical emergency',
          status: 'active',
          createdAt: DateTime.now(),
          userName: 'Karim Mia',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              adminPenaltiesProvider.overrideWith(
                (ref) async => [appealedPenalty],
              ),
            ],
            child: _wrapWithLocale(
              const AdminPenaltiesDeskScreen(),
              locale: const Locale('bn'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Karim Mia'), findsOneWidget);
        expect(find.byKey(const Key('lift_penalty_btn_p-1')), findsOneWidget);
        expect(find.byKey(const Key('approve_appeal_btn_p-1')), findsOneWidget);
        expect(find.byKey(const Key('reject_appeal_btn_p-1')), findsOneWidget);
      },
    );
  });
}
