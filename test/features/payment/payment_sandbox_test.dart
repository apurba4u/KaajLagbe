import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/features/admin/presentation/screens/admin_payments_desk_screen.dart';
import 'package:kaajlagbe/features/payment/data/preview_payment_repository.dart';
import 'package:kaajlagbe/features/payment/presentation/payment_providers.dart';
import 'package:kaajlagbe/features/payment/presentation/screens/secure_payment_screen.dart';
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
  group('PreviewPaymentRepository Sandbox Rules', () {
    test('Failed payment is never marked paid and creates no payout', () async {
      final repo = PreviewPaymentRepository();
      final payment = await repo.createSandboxPayment(
        bookingId: 'booking-fail-1',
        idempotencyKey: 'idem-fail-1',
        providerMethod: 'bkash',
        simulateOutcome: 'failed',
      );

      expect(payment.status, 'failed');
      expect(payment.status, isNot('paid'));
      final payout = await repo.getPayoutForBooking('booking-fail-1');
      expect(payout, isNull);
    });

    test('Duplicate idempotency_key returns existing row without double-charging', () async {
      final repo = PreviewPaymentRepository();
      final first = await repo.createSandboxPayment(
        bookingId: 'booking-idem-1',
        idempotencyKey: 'idem-key-123',
        providerMethod: 'nagad',
        simulateOutcome: 'success',
      );
      final second = await repo.createSandboxPayment(
        bookingId: 'booking-idem-1',
        idempotencyKey: 'idem-key-123',
        providerMethod: 'nagad',
        simulateOutcome: 'success',
      );

      expect(first.id, second.id);
      expect(first.status, 'paid');
    });

    test('Duplicate payment for already-paid booking with new key is rejected', () async {
      final repo = PreviewPaymentRepository();
      await repo.createSandboxPayment(
        bookingId: 'booking-dup-1',
        idempotencyKey: 'idem-dup-1',
        providerMethod: 'bkash',
        simulateOutcome: 'success',
      );

      expect(
        () => repo.createSandboxPayment(
          bookingId: 'booking-dup-1',
          idempotencyKey: 'idem-dup-2',
          providerMethod: 'bkash',
          simulateOutcome: 'success',
        ),
        throwsException,
      );
    });

    test('Payout is held during dispute and released when not disputed', () async {
      final repo = PreviewPaymentRepository();

      final held = await repo.releasePayoutSandbox(
        bookingId: 'preview-booking-disputed',
      );
      expect(held.status, 'held');
      expect(held.holdReason, isNotNull);

      final released = await repo.releasePayoutSandbox(
        bookingId: 'preview-booking-1',
      );
      expect(released.status, 'released');
    });

    test('Admin refund marks payment refunded and holds payout', () async {
      final repo = PreviewPaymentRepository();
      final refund = await repo.adminIssueRefund(
        paymentId: 'preview-pay-1',
        reason: 'Worker no-show confirmed',
      );
      expect(refund.reason, 'Worker no-show confirmed');

      final payment = await repo.getPaymentForBooking('preview-booking-1');
      final payout = await repo.getPayoutForBooking('preview-booking-1');
      expect(payment?.status, 'refunded');
      expect(payout?.status, 'held');
    });
  });

  group('SecurePaymentScreen & AdminPaymentsDeskScreen Widget Tests', () {
    testWidgets('Simulating failed outcome in SecurePaymentScreen marks status failed',
        (tester) async {
      final repo = PreviewPaymentRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paymentRepositoryProvider.overrideWithValue(repo),
          ],
          child: _wrapWithLocale(
            const SecurePaymentScreen(
              bookingId: 'booking-widget-fail',
              workerName: 'Karim Mia',
              wageAmount: 700,
              feeAmount: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final failChip = find.byKey(const Key('simulate_failure_chip'));
      await tester.ensureVisible(failChip);
      await tester.tap(failChip);
      await tester.pumpAndSettle();

      final payBtn = find.byKey(const Key('pay_securely_button'));
      await tester.ensureVisible(payBtn);
      await tester.tap(payBtn);
      await tester.pumpAndSettle();

      final payment = await repo.getPaymentForBooking('booking-widget-fail');
      expect(payment?.status, 'failed');
    });

    testWidgets(
      'AdminPaymentsDeskScreen renders held payouts and payments without overflow at 320px in Bangla',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider
                  .overrideWithValue(PreviewPaymentRepository()),
            ],
            child: _wrapWithLocale(
              const AdminPaymentsDeskScreen(),
              locale: const Locale('bn'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Rahim Uddin'), findsOneWidget);
        expect(find.text('Jamal Hossain'), findsOneWidget);
        expect(find.byKey(const Key('issue_refund_btn_preview-pay-1')), findsOneWidget);
      },
    );
  });
}
