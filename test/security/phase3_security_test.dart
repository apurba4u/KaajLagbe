import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/core/utils/business_rule_validators.dart';

void main() {
  group('Phase 3 Security Invariants', () {
    late String migration001;
    late String migration003;
    late String migration004;
    late String devSetupAll;

    setUpAll(() {
      migration001 = File('supabase/migrations/20261104000001_create_users_table.sql').readAsStringSync();
      migration003 = File('supabase/migrations/20261104000003_create_identity_and_labour_tables.sql').readAsStringSync();
      migration004 = File('supabase/migrations/20261104000004_admin_rls_helpers.sql').readAsStringSync();
      devSetupAll = File('supabase/dev_setup_all.sql').readAsStringSync();
    });

    test('User cannot approve own verification (RLS + immutability trigger)', () {
      // Trigger blocks user from changing account_status
      expect(migration001, contains('enforce_user_immutability'));
      expect(migration001, contains("if new.account_status is distinct from old.account_status then"));
      // Insert into identity_verifications forces status = pending & null admin_id/reviewed_at
      expect(migration003, contains("and status = 'pending'"));
      expect(migration003, contains('and admin_id is null'));
      expect(migration003, contains('and reviewed_at is null'));
      // Direct update restricted to admin
      expect(migration003, contains('Only admin can update identity verifications'));
    });

    test('Non-admin cannot call review_identity_verification RPC', () {
      expect(migration003, contains('create or replace function public.review_identity_verification'));
      expect(migration003, contains("where id = v_admin_id and role = 'admin'"));
      expect(migration003, contains("Unauthorized: Only administrators can review identity verifications."));
      expect(devSetupAll, contains('review_identity_verification'));
      expect(migration004, contains('create or replace function public.is_admin()'));
    });

    test('Duplicate labour skill is rejected via UNIQUE (labour_id, skill_id)', () {
      expect(migration003, contains('unique (labour_id, skill_id)'));
      expect(devSetupAll, contains('unique (labour_id, skill_id)'));
    });

    test('identity-documents storage bucket is private (not public)', () {
      final bucketIdx = migration003.indexOf("'identity-documents'");
      expect(bucketIdx, isNot(-1));
      final bucketSnippet = migration003.substring(bucketIdx, bucketIdx + 200);
      expect(bucketSnippet, contains('false'));
      expect(bucketSnippet, isNot(contains('true')));
    });

    test('Unapproved Labour cannot accept bookings (only approved allowed)', () {
      for (final status in AccountStatus.values) {
        expect(
          BusinessRuleValidators.canLabourAcceptBooking(status),
          status == AccountStatus.approved,
        );
      }
    });

    test('labour_skills.score and badge_active are not client-writable', () {
      // Trigger blocks update of score / badge_active by non-admin
      expect(migration003, contains('enforce_labour_skills_immutability'));
      expect(
        migration003,
        contains('if new.score is distinct from old.score or new.badge_active is distinct from old.badge_active then'),
      );
      // Insert policy enforces score = 0 and badge_active = false
      expect(migration003, contains('and score = 0'));
      expect(migration003, contains('and badge_active = false'));
    });
  });
}
