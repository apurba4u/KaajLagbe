import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/core/utils/business_rule_validators.dart';

void main() {
  group('Phase 8 F1: Suspension & Active User Enforcement Audit', () {
    test('assert_active_user() and check_out enforcement exist in migration 12 and dev_setup_all.sql', () {
      final mig12 = File(
        'supabase/migrations/20261104000012_enforce_active_user_audit.sql',
      ).readAsStringSync();
      final devSetup = File('supabase/dev_setup_all.sql').readAsStringSync();

      expect(mig12.contains('create or replace function public.assert_active_user()'), isTrue);
      expect(mig12.contains('v_user_id := public.assert_active_user();'), isTrue);
      expect(devSetup.contains('create or replace function public.assert_active_user()'), isTrue);
    });

    test('All marketplace RPCs and policies enforce account_status = approved', () {
      final mig05 = File('supabase/migrations/20261104000005_create_jobs_chat_and_search.sql').readAsStringSync();
      final mig06 = File('supabase/migrations/20261104000006_create_bookings_and_work_breaks.sql').readAsStringSync();
      final mig07 = File('supabase/migrations/20261104000007_create_work_sessions_and_checkin_rpcs.sql').readAsStringSync();
      final mig10 = File('supabase/migrations/20261104000010_create_penalties_and_suspension.sql').readAsStringSync();
      final mig11 = File('supabase/migrations/20261104000011_create_payment_sandbox.sql').readAsStringSync();
      final mig12 = File('supabase/migrations/20261104000012_enforce_active_user_audit.sql').readAsStringSync();

      // jobs insert policy
      expect(mig05.contains("u.account_status = 'approved'"), isTrue);
      // create_booking, accept_booking, reject_booking
      expect(mig06.contains('v_customer_status'), isTrue);
      expect(mig06.contains('v_user_status'), isTrue);
      // check_in & check_out
      expect(mig07.contains('v_user_status'), isTrue);
      expect(mig12.contains('assert_active_user()'), isTrue);
      // cast_skill_vote
      expect(mig10.contains('v_customer_status'), isTrue);
      // create_sandbox_payment
      expect(mig11.contains('v_customer_status'), isTrue);
    });

    test('BusinessRuleValidators blocks suspended and permanentlyBanned accounts from accepting', () {
      expect(BusinessRuleValidators.canLabourAcceptBooking(AccountStatus.approved), isTrue);
      expect(BusinessRuleValidators.canLabourAcceptBooking(AccountStatus.suspended), isFalse);
      expect(BusinessRuleValidators.canLabourAcceptBooking(AccountStatus.permanentlyBanned), isFalse);
      expect(BusinessRuleValidators.canLabourAcceptBooking(AccountStatus.pendingVerification), isFalse);
    });
  });
}
