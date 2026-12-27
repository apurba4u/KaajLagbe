/// Domain model for an on-site work session created by `check_in` RPC.
class WorkSession {
  final String id;
  final String bookingId;
  final String labourId;
  final DateTime checkinAt;
  final DateTime? checkoutAt;
  final String verifiedByMethod; // 'qr' | 'otp'
  final String status; // 'active' | 'completed'

  const WorkSession({
    required this.id,
    required this.bookingId,
    required this.labourId,
    required this.checkinAt,
    this.checkoutAt,
    required this.verifiedByMethod,
    required this.status,
  });

  factory WorkSession.fromJson(Map<String, dynamic> json) {
    return WorkSession(
      id: json['id'] as String,
      bookingId: json['booking_id'] as String,
      labourId: json['labour_id'] as String,
      checkinAt: DateTime.parse(json['checkin_at'] as String),
      checkoutAt: json['checkout_at'] != null
          ? DateTime.parse(json['checkout_at'] as String)
          : null,
      verifiedByMethod: json['verified_by_method'] as String,
      status: json['status'] as String,
    );
  }

  WorkSession copyWith({
    DateTime? checkoutAt,
    String? status,
  }) {
    return WorkSession(
      id: id,
      bookingId: bookingId,
      labourId: labourId,
      checkinAt: checkinAt,
      checkoutAt: checkoutAt ?? this.checkoutAt,
      verifiedByMethod: verifiedByMethod,
      status: status ?? this.status,
    );
  }
}

/// Customer-only check-in OTP and QR payload for a confirmed booking.
class BookingCheckinCode {
  final String bookingId;
  final String otpCode;
  final String qrPayload;
  final int failedAttempts;
  final int maxAttempts;

  const BookingCheckinCode({
    required this.bookingId,
    required this.otpCode,
    required this.qrPayload,
    this.failedAttempts = 0,
    this.maxAttempts = 5,
  });

  factory BookingCheckinCode.fromJson(Map<String, dynamic> json) {
    return BookingCheckinCode(
      bookingId: json['booking_id'] as String,
      otpCode: json['otp_code'] as String,
      qrPayload: json['qr_payload'] as String,
      failedAttempts: (json['failed_attempts'] as int?) ?? 0,
      maxAttempts: (json['max_attempts'] as int?) ?? 5,
    );
  }
}
