import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/features/booking/data/preview_booking_repository.dart';
import 'package:kaajlagbe/features/preview/domain/preview_data.dart';

void main() {
  group('Phase 5 Booking & Security Invariants', () {
    late String migration006;
    late String devSetupAll;

    setUpAll(() {
      migration006 = File('supabase/migrations/20261104000006_create_bookings_and_work_breaks.sql')
          .readAsStringSync();
      devSetupAll = File('supabase/dev_setup_all.sql').readAsStringSync();
    });

    test('Interval mismatch is rejected in SQL RPC and PreviewBookingRepository', () async {
      expect(migration006, contains('Work-hour mismatch'));
      expect(migration006, contains('p_start_time < v_avail_start or p_end_time > v_avail_end'));
      expect(devSetupAll, contains('Work-hour mismatch'));

      final repo = PreviewBookingRepository();
      // Karim availability is 09:00-18:00; 19:00-21:00 must fail
      await expectLater(
        () => repo.createBooking(
          labourId: PreviewData.labour1Id,
          workDate: DateTime.now().add(const Duration(days: 2)),
          startTime: '19:00',
          endTime: '21:00',
          wage: 1200,
        ),
        throwsException,
      );
    });

    test('Overlapping confirmed bookings are rejected by exclusion constraint and repo', () async {
      expect(migration006, contains('bookings_no_confirmed_overlap'));
      expect(migration006, contains('exclude using gist'));
      expect(migration006, contains('Schedule conflict'));
      expect(devSetupAll, contains('bookings_no_confirmed_overlap'));

      final repo = PreviewBookingRepository();
      // PreviewBookingRepository seeds a confirmed booking today 15:00-17:00
      await expectLater(
        () => repo.createBooking(
          labourId: PreviewData.labour1Id,
          workDate: DateTime.now(),
          startTime: '16:00',
          endTime: '18:00',
          wage: 1200,
        ),
        throwsException,
      );
    });

    test('Unapproved labour cannot accept booking and client cannot set status directly', () {
      expect(migration006, contains('create or replace function public.accept_booking'));
      expect(migration006, contains("v_user_status is distinct from 'approved'"));
      expect(migration006, contains('Unauthorized: Only approved labours can accept bookings.'));
      expect(migration006, contains('enforce_booking_status_immutability'));
      expect(
        migration006,
        contains('Unauthorized: Booking status can only be changed via server-side RPCs.'),
      );
    });

    test('Status changes are logged automatically in booking_status_history', () {
      expect(migration006, contains('create table if not exists public.booking_status_history'));
      expect(migration006, contains('trg_log_booking_status_change'));
      expect(migration006, contains('insert into public.booking_status_history'));
      expect(devSetupAll, contains('trg_log_booking_status_change'));
    });
  });
}
