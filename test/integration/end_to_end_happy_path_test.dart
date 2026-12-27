import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/core/utils/business_rule_validators.dart';
import 'package:kaajlagbe/features/booking/data/preview_booking_repository.dart';
import 'package:kaajlagbe/features/dispute/data/preview_dispute_repository.dart';
import 'package:kaajlagbe/features/dispute/data/preview_penalty_repository.dart';
import 'package:kaajlagbe/features/payment/data/preview_payment_repository.dart';
import 'package:kaajlagbe/features/preview/domain/preview_data.dart';

void main() {
  group('End-to-End Marketplace Happy Path (Preview Repositories)', () {
    test(
      'Full lifecycle: time-matched book -> accept -> OTP check-in -> check-out -> sandbox pay -> vote -> complaint -> admin decision -> penalty/lift',
      () async {
        final bookingRepo = PreviewBookingRepository();
        final paymentRepo = PreviewPaymentRepository();
        final disputeRepo = PreviewDisputeRepository();
        final penaltyRepo = PreviewPenaltyRepository();

        // 1. Work-hour matching check before booking
        final day = DateTime(2026, 12, 28);
        expect(
          BusinessRuleValidators.isWorkHourMatching(
            customerStartTime: DateTime(day.year, day.month, day.day, 10, 0),
            customerEndTime: DateTime(day.year, day.month, day.day, 12, 0),
            labourAvailableStart: DateTime(day.year, day.month, day.day, 9, 0),
            labourAvailableEnd: DateTime(day.year, day.month, day.day, 18, 0),
          ),
          isTrue,
        );

        // 2. Customer creates booking
        final booking = await bookingRepo.createBooking(
          labourId: PreviewData.labour1Id,
          workDate: DateTime.now().add(const Duration(days: 1)),
          startTime: '10:00',
          endTime: '12:00',
          wage: 1200,
          skillId: 'skill-electrician',
        );
        expect(booking.status, 'pending');

        // 3. Approved labour accepts booking
        expect(
          BusinessRuleValidators.canLabourAcceptBooking(AccountStatus.approved),
          isTrue,
        );
        final accepted = await bookingRepo.acceptBooking(booking.id);
        expect(accepted.status, 'confirmed');

        // 4. OTP check-in & check-out
        final code = await bookingRepo.getCheckinCode(booking.id);
        final sessionIn = await bookingRepo.checkIn(
          booking.id,
          code?.otpCode ?? '123456',
          method: 'otp',
        );
        expect(sessionIn.status, 'active');

        final sessionOut = await bookingRepo.checkOut(booking.id);
        expect(sessionOut.status, 'completed');

        // 5. Secure Payment (Sandbox) + payout release
        final payment = await paymentRepo.createSandboxPayment(
          bookingId: booking.id,
          idempotencyKey: 'e2e-idem-${booking.id}',
          providerMethod: 'bkash',
          simulateOutcome: 'success',
        );
        expect(payment.status, 'paid');

        final payout = await paymentRepo.releasePayoutSandbox(bookingId: booking.id);
        expect(payout.status, 'released');

        // 6. Skill vote -> score & badge calculation
        final voteRes = await bookingRepo.castSkillVote(
          bookingId: booking.id,
          skillId: 'skill-electrician',
          vote: 'positive',
        );
        expect(voteRes['ok'], isTrue);
        final score = BusinessRuleValidators.calculateSkillScore(
          positiveVotes: 201,
          negativeVotes: 2,
        );
        expect(score, 200.0);
        expect(BusinessRuleValidators.isBadgeActive(score), isTrue);

        // 7. Complaint -> Admin decision -> Penalty -> Lift
        final complaint = await disputeRepo.submitComplaint(
          bookingId: booking.id,
          category: 'late_arrival',
          reason: 'Arrived 45 minutes late.',
        );
        expect(complaint.status, 'submitted');

        final decided = await disputeRepo.adminIssueDecision(
          complaintId: complaint.id,
          decision: 'partial',
          decisionNote: 'Confirmed late arrival.',
        );
        expect(decided.decision, 'partial');

        final penalty = await penaltyRepo.applyPenalty(
          complaintId: complaint.id,
          userId: PreviewData.labour1Id,
          penaltyType: 'temporary_suspension',
          reason: 'Late arrival verified.',
          durationDays: 3,
        );
        expect(penalty.status, 'active');

        final lifted = await penaltyRepo.liftPenalty(
          penaltyId: penalty.id,
          reason: 'Warning acknowledged.',
        );
        expect(lifted.status, 'lifted');
      },
    );
  });
}
