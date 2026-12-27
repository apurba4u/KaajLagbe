import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/booking.dart';
import '../domain/booking_repository.dart';
import '../domain/work_session.dart';

/// Supabase RPC-backed implementation of [BookingRepository].
class SupabaseBookingRepository implements BookingRepository {
  final SupabaseClient _supabase;

  SupabaseBookingRepository(this._supabase);

  @override
  Future<Booking> createBooking({
    required String labourId,
    required DateTime workDate,
    required String startTime,
    required String endTime,
    required double wage,
    String? skillId,
    String? jobId,
    String? agreedTerms,
    String? restStart,
    String? restEnd,
  }) async {
    final dateStr = workDate.toIso8601String().split('T').first;
    final res = await _supabase.rpc('create_booking', params: {
      'p_labour_id': labourId,
      'p_work_date': dateStr,
      'p_start_time': startTime,
      'p_end_time': endTime,
      'p_wage': wage,
      'p_skill_id': ?skillId,
      'p_job_id': ?jobId,
      if (agreedTerms != null && agreedTerms.trim().isNotEmpty)
        'p_agreed_terms': agreedTerms.trim(),
      'p_rest_start': ?restStart,
      'p_rest_end': ?restEnd,
    });

    return Booking.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Booking> acceptBooking(String bookingId) async {
    final res = await _supabase.rpc('accept_booking', params: {
      'p_booking_id': bookingId,
    });
    return Booking.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Booking> rejectBooking(String bookingId, {String? reason}) async {
    final res = await _supabase.rpc('reject_booking', params: {
      'p_booking_id': bookingId,
      if (reason != null && reason.trim().isNotEmpty) 'p_reason': reason.trim(),
    });
    return Booking.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Booking> cancelBooking(String bookingId, {String? reason}) async {
    final res = await _supabase.rpc('cancel_booking', params: {
      'p_booking_id': bookingId,
      if (reason != null && reason.trim().isNotEmpty) 'p_reason': reason.trim(),
    });
    return Booking.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<List<Booking>> getCustomerBookings(String customerId) async {
    final rows = await _supabase
        .from('bookings')
        .select(
          '*, labour:users!bookings_labour_id_fkey(full_name), skills(name, name_bn)',
        )
        .eq('customer_id', customerId)
        .order('work_date', ascending: true)
        .order('start_time', ascending: true);

    return (rows as List<dynamic>)
        .map((e) => Booking.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<Booking>> getLabourBookings(String labourId) async {
    final rows = await _supabase
        .from('bookings')
        .select(
          '*, customer:users!bookings_customer_id_fkey(full_name), skills(name, name_bn)',
        )
        .eq('labour_id', labourId)
        .order('work_date', ascending: true)
        .order('start_time', ascending: true);

    return (rows as List<dynamic>)
        .map((e) => Booking.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<BookingCheckinCode?> getCheckinCode(String bookingId) async {
    final res = await _supabase.rpc('get_booking_checkin_code', params: {
      'p_booking_id': bookingId,
    });
    if (res == null) return null;
    return BookingCheckinCode.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<WorkSession?> getWorkSession(String bookingId) async {
    final rows = await _supabase
        .from('work_sessions')
        .select()
        .eq('booking_id', bookingId)
        .limit(1);
    final list = rows as List<dynamic>;
    if (list.isEmpty) return null;
    return WorkSession.fromJson(Map<String, dynamic>.from(list.first as Map));
  }

  @override
  Future<WorkSession> checkIn(
    String bookingId,
    String code, {
    String method = 'otp',
  }) async {
    final res = await _supabase.rpc('check_in', params: {
      'p_booking_id': bookingId,
      'p_code': code,
      'p_method': method,
    });
    final map = Map<String, dynamic>.from(res as Map);
    if (map['ok'] != true) {
      throw Exception(map['error'] as String? ?? 'Check-in failed.');
    }
    return WorkSession.fromJson(
      Map<String, dynamic>.from(map['session'] as Map),
    );
  }

  @override
  Future<WorkSession> checkOut(String bookingId) async {
    final res = await _supabase.rpc('check_out', params: {
      'p_booking_id': bookingId,
    });
    return WorkSession.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Map<String, dynamic>> castSkillVote({
    required String bookingId,
    required String skillId,
    required String vote,
  }) async {
    final res = await _supabase.rpc('cast_skill_vote', params: {
      'p_booking_id': bookingId,
      'p_skill_id': skillId,
      'p_vote': vote,
    });
    return Map<String, dynamic>.from(res as Map);
  }
}
