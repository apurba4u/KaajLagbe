import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/utils/business_rule_validators.dart';
import 'package:kaajlagbe/features/booking/data/preview_booking_repository.dart';
import 'package:kaajlagbe/features/preview/domain/preview_data.dart';

void main() {
  group('Phase 6 Skill Voting, Score & Badge Invariants', () {
    late String migration008;
    late String devSetupAll;

    setUpAll(() {
      migration008 = File(
        'supabase/migrations/20261104000008_create_skill_votes_and_scoring.sql',
      ).readAsStringSync();
      devSetupAll = File('supabase/dev_setup_all.sql').readAsStringSync();
    });

    test('Score formula: positive +1, negative -0.5, floor at 0, badge at >= 200', () {
      expect(
        BusinessRuleValidators.calculateSkillScore(positiveVotes: 1, negativeVotes: 0),
        1.0,
      );
      expect(
        BusinessRuleValidators.calculateSkillScore(positiveVotes: 0, negativeVotes: 1),
        0.0, // floor at 0
      );
      expect(
        BusinessRuleValidators.calculateSkillScore(positiveVotes: 2, negativeVotes: 1),
        1.5,
      );

      // Exact boundary: 202 pos / 4 neg = 200 -> badge earned
      final scoreEarned = BusinessRuleValidators.calculateSkillScore(
        positiveVotes: 202,
        negativeVotes: 4,
      );
      expect(scoreEarned, 200.0);
      expect(BusinessRuleValidators.isBadgeActive(scoreEarned), isTrue);

      // Below threshold: 200 pos / 20 neg = 190 -> badge inactive
      final scoreDropped = BusinessRuleValidators.calculateSkillScore(
        positiveVotes: 200,
        negativeVotes: 20,
      );
      expect(scoreDropped, 190.0);
      expect(BusinessRuleValidators.isBadgeActive(scoreDropped), isFalse);
    });

    test('Duplicate vote is rejected in SQL RPC and PreviewBookingRepository', () async {
      expect(migration008, contains('unique (customer_id, labour_id, skill_id)'));
      expect(migration008, contains('Duplicate vote'));
      expect(devSetupAll, contains('Duplicate vote'));

      final repo = PreviewBookingRepository();
      // Complete preview-booking-2 via valid check-in + check-out
      await repo.checkIn('preview-booking-2', '739204');
      await repo.checkOut('preview-booking-2');

      final res = await repo.castSkillVote(
        bookingId: 'preview-booking-2',
        skillId: 'skill-electrician',
        vote: 'positive',
      );
      expect(res['score'], 1.0);
      expect(res['badge_active'], isFalse);

      // Second vote for same (customer, labour, skill) must fail
      await expectLater(
        () => repo.castSkillVote(
          bookingId: 'preview-booking-2',
          skillId: 'skill-electrician',
          vote: 'positive',
        ),
        throwsException,
      );
    });

    test('Vote without completed verified booking is rejected', () async {
      expect(migration008, contains('Booking not completed'));
      expect(migration008, contains('Unverified work session'));

      final repo = PreviewBookingRepository();
      // preview-booking-1 is pending (not completed, no work session)
      await expectLater(
        () => repo.castSkillVote(
          bookingId: 'preview-booking-1',
          skillId: 'skill-electrician',
          vote: 'positive',
        ),
        throwsException,
      );
    });

    test('Client cannot alter score directly & badge is scoped per skill', () async {
      expect(migration008, contains('enforce_labour_skills_immutability'));
      expect(
        migration008,
        contains('Skill score and badge status are calculated strictly server-side.'),
      );
      expect(migration008, contains('where labour_id = p_labour_id and skill_id = p_skill_id'));
      expect(migration008, contains('insert into public.audit_logs'));
      expect(migration008, contains('admin_void_skill_vote'));
      expect(devSetupAll, contains('create or replace function public.cast_skill_vote'));

      // Voting on skill-electrician does not grant badge or votes to skill-plumber
      final repo = PreviewBookingRepository();
      final plumberBooking = await repo.createBooking(
        labourId: PreviewData.labour1Id,
        workDate: DateTime.now().add(const Duration(days: 3)),
        startTime: '10:00',
        endTime: '12:00',
        wage: 1200,
        skillId: 'skill-plumber',
      );
      await repo.acceptBooking(plumberBooking.id);
      await repo.checkIn(plumberBooking.id, '739204');
      await repo.checkOut(plumberBooking.id);

      final plumberVote = await repo.castSkillVote(
        bookingId: plumberBooking.id,
        skillId: 'skill-plumber',
        vote: 'negative',
      );
      // Floor at 0.0 for plumber, independent of electrician votes
      expect(plumberVote['score'], 0.0);
      expect(plumberVote['badge_active'], isFalse);
    });
  });
}
