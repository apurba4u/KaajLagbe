import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/features/admin/presentation/screens/admin_complaints_desk_screen.dart';
import 'package:kaajlagbe/features/dispute/data/preview_dispute_repository.dart';
import 'package:kaajlagbe/features/dispute/presentation/dispute_providers.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';

void main() {
  group('Phase 7 Part 1 Complaints & Disputes Security Invariants', () {
    late String migration009;
    late String devSetupAll;

    setUpAll(() {
      migration009 = File(
        'supabase/migrations/20261104000009_create_complaints_and_disputes.sql',
      ).readAsStringSync();
      devSetupAll = File('supabase/dev_setup_all.sql').readAsStringSync();
    });

    test('Complaint requires a valid own booking', () {
      expect(
        migration009,
        contains('You can only file a complaint for your own booking.'),
      );
      expect(migration009, contains('create or replace function public.submit_complaint'));
      expect(devSetupAll, contains('create or replace function public.submit_complaint'));
    });

    test('Third party cannot read complaints, evidence, responses, or appeals', () {
      expect(migration009, contains('complainant_id = auth.uid()'));
      expect(migration009, contains('against_id = auth.uid()'));
      expect(migration009, contains("'complaint-evidence', 'complaint-evidence', false"));
      expect(devSetupAll, contains("'complaint-evidence', 'complaint-evidence', false"));
    });

    test('Only admin can decide & no_violation creates no automatic penalty', () {
      expect(
        migration009,
        contains('Unauthorized: Only administrators can issue complaint decisions.'),
      );
      expect(migration009, contains("if p_decision not in ('no_violation', 'partial', 'confirmed')"));
      expect(migration009, isNot(contains('insert into public.penalties')));
    });

    test('PreviewDisputeRepository enforces submit, respond, decision, and appeal flow', () async {
      final repo = PreviewDisputeRepository();

      await expectLater(
        () => repo.submitComplaint(
          bookingId: 'preview-booking-2',
          category: 'poor_quality',
          reason: '   ',
        ),
        throwsException,
      );

      final c = await repo.submitComplaint(
        bookingId: 'preview-booking-2',
        category: 'poor_quality',
        reason: 'Loose wiring',
      );
      expect(c.status, 'submitted');

      final resp = await repo.respondToComplaint(
        complaintId: c.id,
        message: 'Will fix tomorrow',
      );
      expect(resp.message, 'Will fix tomorrow');

      final decided = await repo.adminIssueDecision(
        complaintId: c.id,
        decision: 'no_violation',
        decisionNote: 'Evidence inconclusive',
      );
      expect(decided.decision, 'no_violation');
      expect(decided.status, 'decision_issued');

      final appealed = await repo.appealDecision(
        complaintId: c.id,
        reason: 'Uploading clearer photo',
      );
      expect(appealed.status, 'pending');
    });

    testWidgets('AdminComplaintsDeskScreen renders complaints and issues decision', (tester) async {
      final repo = PreviewDisputeRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            disputeRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: [Locale('bn'), Locale('en')],
            home: AdminComplaintsDeskScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Rahim Uddin vs Karim Mia'), findsOneWidget);
      await tester.tap(find.byKey(const Key('issue_decision_btn_preview-complaint-1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('admin_decision_note_field')),
        'Checked evidence, no violation.',
      );
      await tester.tap(find.byKey(const Key('confirm_decision_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Decision: no_violation'), findsOneWidget);
    });
  });
}
