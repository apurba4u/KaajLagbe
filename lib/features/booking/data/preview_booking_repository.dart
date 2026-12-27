import '../../../core/utils/business_rule_validators.dart';
import '../../preview/domain/preview_data.dart';
import '../domain/booking.dart';
import '../domain/booking_repository.dart';

/// In-memory preview implementation of [BookingRepository] enforcing the same
/// work-hour matching and overlap invariants as the Supabase backend.
class PreviewBookingRepository implements BookingRepository {
  final List<Booking> _bookings = [
    Booking(
      id: 'preview-booking-1',
      customerId: PreviewData.customer1Id,
      labourId: PreviewData.labour1Id,
      workDate: DateTime.now().add(const Duration(days: 1)),
      startTime: '10:00',
      endTime: '12:00',
      wage: 1200,
      agreedTerms: 'Check main distribution box and ceiling fan',
      customerAgreed: true,
      labourAgreed: false,
      status: 'pending',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      customerName: 'Rahim Uddin',
      labourName: 'Karim Mia',
      skillName: 'Electrician',
      skillNameBn: 'ইলেকট্রিশিয়ান',
    ),
    Booking(
      id: 'preview-booking-2',
      customerId: PreviewData.customer1Id,
      labourId: PreviewData.labour1Id,
      workDate: DateTime.now(),
      startTime: '15:00',
      endTime: '17:00',
      wage: 1200,
      agreedTerms: 'Kitchen socket repair',
      customerAgreed: true,
      labourAgreed: true,
      status: 'confirmed',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      customerName: 'Rahim Uddin',
      labourName: 'Karim Mia',
      skillName: 'Electrician',
      skillNameBn: 'ইলেকট্রিশিয়ান',
    ),
  ];

  DateTime _combine(DateTime date, String hhmm) {
    final parts = hhmm.split(':');
    return DateTime(
      date.year,
      date.month,
      date.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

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
    final reqStart = _combine(workDate, startTime);
    final reqEnd = _combine(workDate, endTime);

    // Default Karim availability: 09:00-18:00
    final availStart = _combine(workDate, '09:00');
    final availEnd = _combine(workDate, '18:00');

    if (!BusinessRuleValidators.isWorkHourMatching(
      customerStartTime: reqStart,
      customerEndTime: reqEnd,
      labourAvailableStart: availStart,
      labourAvailableEnd: availEnd,
    )) {
      throw Exception('Work-hour mismatch: Outside labour availability (09:00-18:00).');
    }

    final hasOverlap = _bookings.any((b) {
      if (b.labourId != labourId) return false;
      if (b.status != 'confirmed' && b.status != 'in_progress') return false;
      if (b.workDate.year != workDate.year ||
          b.workDate.month != workDate.month ||
          b.workDate.day != workDate.day) {
        return false;
      }
      final bStart = _combine(b.workDate, b.startTime);
      final bEnd = _combine(b.workDate, b.endTime);
      return reqStart.isBefore(bEnd) && reqEnd.isAfter(bStart);
    });

    if (hasOverlap) {
      throw Exception('Schedule conflict: Overlapping confirmed booking exists.');
    }

    final created = Booking(
      id: 'preview-booking-${DateTime.now().millisecondsSinceEpoch}',
      jobId: jobId,
      customerId: PreviewData.customer1Id,
      labourId: labourId,
      skillId: skillId,
      workDate: workDate,
      startTime: startTime,
      endTime: endTime,
      wage: wage,
      agreedTerms: agreedTerms,
      customerAgreed: true,
      labourAgreed: false,
      status: 'pending',
      createdAt: DateTime.now(),
      customerName: 'Rahim Uddin',
      labourName: 'Karim Mia',
      skillName: 'Electrician',
      skillNameBn: 'ইলেকট্রিশিয়ান',
    );
    _bookings.insert(0, created);
    return created;
  }

  @override
  Future<Booking> acceptBooking(String bookingId) async {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) throw Exception('Booking not found.');
    final updated = _bookings[idx].copyWith(
      labourAgreed: true,
      status: _bookings[idx].customerAgreed ? 'confirmed' : 'accepted',
    );
    _bookings[idx] = updated;
    return updated;
  }

  @override
  Future<Booking> rejectBooking(String bookingId, {String? reason}) async {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) throw Exception('Booking not found.');
    final updated = _bookings[idx].copyWith(status: 'cancelled');
    _bookings[idx] = updated;
    return updated;
  }

  @override
  Future<Booking> cancelBooking(String bookingId, {String? reason}) async {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) throw Exception('Booking not found.');
    final updated = _bookings[idx].copyWith(status: 'cancelled');
    _bookings[idx] = updated;
    return updated;
  }

  @override
  Future<List<Booking>> getCustomerBookings(String customerId) async {
    return _bookings.where((b) => b.customerId == customerId).toList();
  }

  @override
  Future<List<Booking>> getLabourBookings(String labourId) async {
    return _bookings.where((b) => b.labourId == labourId).toList();
  }
}
