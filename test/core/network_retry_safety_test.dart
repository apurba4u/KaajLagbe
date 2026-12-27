import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/features/payment/data/preview_payment_repository.dart';
import 'package:kaajlagbe/features/payment/domain/payment_models.dart';
import 'package:kaajlagbe/features/payment/presentation/payment_providers.dart';
import 'package:kaajlagbe/features/payment/presentation/screens/secure_payment_screen.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';

class _FlakyPaymentRepository extends PreviewPaymentRepository {
  int callCount = 0;
  bool shouldFail = true;
  Completer<void>? gate;

  @override
  Future<SandboxPayment> createSandboxPayment({
    required String bookingId,
    required String idempotencyKey,
    required String providerMethod,
    String simulateOutcome = 'success',
  }) async {
    callCount++;
    if (gate != null) {
      await gate!.future;
    }
    if (shouldFail) {
      throw Exception('Network timeout: please try again.');
    }
    return super.createSandboxPayment(
      bookingId: bookingId,
      idempotencyKey: idempotencyKey,
      providerMethod: providerMethod,
      simulateOutcome: simulateOutcome,
    );
  }
}

void main() {
  group('NFR-09 Network Failure Safety & No Double-Submit Tests', () {
    testWidgets(
      'Payment button disables while loading (no double-submit) and shows Retry on network failure',
      (tester) async {
        final flakyRepo = _FlakyPaymentRepository();
        final gate = Completer<void>();
        flakyRepo.gate = gate;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider.overrideWithValue(flakyRepo),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SecurePaymentScreen(
                bookingId: 'b-retry-1',
                workerName: 'Karim Mia',
                wageAmount: 700,
                feeAmount: 0,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final payBtn = find.byKey(const Key('pay_securely_button'));
        await tester.ensureVisible(payBtn);

        // Tap twice rapidly while in-flight -> only 1 RPC call should occur
        await tester.tap(payBtn);
        await tester.pump();
        await tester.tap(payBtn);
        await tester.pump();
        expect(flakyRepo.callCount, 1);

        // Complete the in-flight request with failure
        gate.complete();
        await tester.pumpAndSettle();

        // Retry SnackBarAction appears
        expect(find.text('Retry'), findsOneWidget);

        // Now allow retry to succeed
        flakyRepo.gate = null;
        flakyRepo.shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(flakyRepo.callCount, 2);
        final saved = await flakyRepo.getPaymentForBooking('b-retry-1');
        expect(saved?.status, 'paid');
      },
    );
  });
}
