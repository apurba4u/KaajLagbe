import 'booking.dart';
import 'work_session.dart';

/// Contract for creating and managing bookings and work sessions via server-side RPCs.
abstract class BookingRepository {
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
  });

  Future<Booking> acceptBooking(String bookingId);

  Future<Booking> rejectBooking(String bookingId, {String? reason});

  Future<Booking> cancelBooking(String bookingId, {String? reason});

  Future<List<Booking>> getCustomerBookings(String customerId);

  Future<List<Booking>> getLabourBookings(String labourId);

  Future<BookingCheckinCode?> getCheckinCode(String bookingId);

  Future<WorkSession?> getWorkSession(String bookingId);

  Future<WorkSession> checkIn(
    String bookingId,
    String code, {
    String method = 'otp',
  });

  Future<WorkSession> checkOut(String bookingId);

  Future<Map<String, dynamic>> castSkillVote({
    required String bookingId,
    required String skillId,
    required String vote,
  });
}
