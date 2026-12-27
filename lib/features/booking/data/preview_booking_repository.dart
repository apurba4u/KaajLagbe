import '../../../core/utils/business_rule_validators.dart';
import '../../preview/domain/preview_data.dart';
import '../domain/booking.dart';
import '../domain/booking_repository.dart';
import '../domain/work_session.dart';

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

  final Map<String, BookingCheckinCode> _checkinCodes = {
    'preview-booking-2': const BookingCheckinCode(
      bookingId: 'preview-booking-2',
      otpCode: '739204',
      qrPayload: 'KAAJLAGBE:CHECKIN:preview-booking-2:739204',
    ),
  };

  final Map<String, WorkSession> _sessions = {};

  @override
  Future<List<Booking>> getLabourBookings(String labourId) async {
    return _bookings.where((b) => b.labourId == labourId).toList();
  }

  @override
  Future<BookingCheckinCode?> getCheckinCode(String bookingId) async {
    return _checkinCodes[bookingId] ??
        BookingCheckinCode(
          bookingId: bookingId,
          otpCode: '739204',
          qrPayload: 'KAAJLAGBE:CHECKIN:$bookingId:739204',
        );
  }

  @override
  Future<WorkSession?> getWorkSession(String bookingId) async {
    return _sessions[bookingId];
  }

  @override
  Future<WorkSession> checkIn(
    String bookingId,
    String code, {
    String method = 'otp',
  }) async {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) throw Exception('Booking not found.');
    final booking = _bookings[idx];
    if (booking.status != 'confirmed') {
      throw Exception('Invalid booking status: Check-in requires a confirmed booking.');
    }

    final existingCode = _checkinCodes[bookingId] ??
        BookingCheckinCode(
          bookingId: bookingId,
          otpCode: '739204',
          qrPayload: 'KAAJLAGBE:CHECKIN:$bookingId:739204',
        );

    if (existingCode.failedAttempts >= existingCode.maxAttempts) {
      throw Exception('Too many failed check-in attempts. Check-in is locked.');
    }

    final clean = code.trim();
    final matches = (method == 'otp' && clean == existingCode.otpCode) ||
        (method == 'qr' &&
            (clean == existingCode.qrPayload || clean == existingCode.otpCode));

    if (!matches) {
      final nextFailed = existingCode.failedAttempts + 1;
      _checkinCodes[bookingId] = BookingCheckinCode(
        bookingId: bookingId,
        otpCode: existingCode.otpCode,
        qrPayload: existingCode.qrPayload,
        failedAttempts: nextFailed,
        maxAttempts: existingCode.maxAttempts,
      );
      final remaining = existingCode.maxAttempts - nextFailed;
      throw Exception(
        'Invalid check-in code. ${remaining < 0 ? 0 : remaining} attempts remaining.',
      );
    }

    final session = WorkSession(
      id: 'preview-session-${DateTime.now().millisecondsSinceEpoch}',
      bookingId: bookingId,
      labourId: booking.labourId,
      checkinAt: DateTime.now(),
      verifiedByMethod: method,
      status: 'active',
    );
    _sessions[bookingId] = session;
    _bookings[idx] = booking.copyWith(status: 'in_progress');
    return session;
  }

  @override
  Future<WorkSession> checkOut(String bookingId) async {
    final session = _sessions[bookingId];
    if (session == null || session.status != 'active') {
      throw Exception('No active work session found for this booking.');
    }
    final completed = session.copyWith(
      checkoutAt: DateTime.now(),
      status: 'completed',
    );
    _sessions[bookingId] = completed;
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx != -1) {
      _bookings[idx] = _bookings[idx].copyWith(status: 'completed');
    }
    return completed;
  }

  final Set<String> _votedKeys = {};
  final Map<String, ({int pos, int neg})> _voteCounts = {};

  @override
  Future<Map<String, dynamic>> castSkillVote({
    required String bookingId,
    required String skillId,
    required String vote,
  }) async {
    if (vote != 'positive' && vote != 'negative') {
      throw Exception('Invalid vote: Must be positive or negative.');
    }
    final booking = _bookings.cast<Booking?>().firstWhere(
          (b) => b?.id == bookingId,
          orElse: () => null,
        );
    if (booking == null) throw Exception('Booking not found.');
    if (booking.status != 'completed') {
      throw Exception('Booking not completed: You can only vote after completion.');
    }
    final session = _sessions[bookingId];
    if (session == null || session.status != 'completed') {
      throw Exception('Unverified work session: Completed work session required to vote.');
    }

    final voteKey = '${booking.customerId}:${booking.labourId}:$skillId';
    if (_votedKeys.contains(voteKey)) {
      throw Exception('Duplicate vote: You have already rated this worker for this skill.');
    }

    _votedKeys.add(voteKey);
    final skillKey = '${booking.labourId}:$skillId';
    final current = _voteCounts[skillKey] ?? (pos: 0, neg: 0);
    final next = vote == 'positive'
        ? (pos: current.pos + 1, neg: current.neg)
        : (pos: current.pos, neg: current.neg + 1);
    _voteCounts[skillKey] = next;

    final score = BusinessRuleValidators.calculateSkillScore(
      positiveVotes: next.pos,
      negativeVotes: next.neg,
    );
    final badgeActive = BusinessRuleValidators.isBadgeActive(score);

    return {
      'ok': true,
      'vote': vote,
      'score': score,
      'badge_active': badgeActive,
    };
  }
}
