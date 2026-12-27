/// Domain model for a sandbox payment record (`public.payments`).
class SandboxPayment {
  final String id;
  final String bookingId;
  final String customerId;
  final double amount;
  final String status; // 'pending' | 'paid' | 'failed' | 'refunded'
  final String idempotencyKey;
  final String? providerRef;
  final String providerMethod;
  final bool simulated;
  final DateTime createdAt;
  final String? customerName;

  const SandboxPayment({
    required this.id,
    required this.bookingId,
    required this.customerId,
    required this.amount,
    required this.status,
    required this.idempotencyKey,
    this.providerRef,
    this.providerMethod = 'bkash',
    this.simulated = true,
    required this.createdAt,
    this.customerName,
  });

  factory SandboxPayment.fromJson(Map<String, dynamic> json) {
    final customerMap = json['customer'] as Map<String, dynamic>?;
    return SandboxPayment(
      id: json['id'] as String,
      bookingId: json['booking_id'] as String,
      customerId: json['customer_id'] as String,
      amount: (json['amount'] as num).toDouble(),
      status: json['status'] as String,
      idempotencyKey: json['idempotency_key'] as String,
      providerRef: json['provider_ref'] as String?,
      providerMethod: (json['provider_method'] as String?) ?? 'bkash',
      simulated: (json['simulated'] as bool?) ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      customerName: customerMap?['full_name'] as String?,
    );
  }

  SandboxPayment copyWith({
    String? status,
    String? providerRef,
  }) {
    return SandboxPayment(
      id: id,
      bookingId: bookingId,
      customerId: customerId,
      amount: amount,
      status: status ?? this.status,
      idempotencyKey: idempotencyKey,
      providerRef: providerRef ?? this.providerRef,
      providerMethod: providerMethod,
      simulated: simulated,
      createdAt: createdAt,
      customerName: customerName,
    );
  }
}

/// Domain model for a simulated worker payout (`public.payouts`).
class SandboxPayout {
  final String id;
  final String bookingId;
  final String labourId;
  final double amount;
  final String status; // 'pending' | 'released' | 'held'
  final bool simulated;
  final String? holdReason;
  final DateTime? releasedAt;
  final DateTime createdAt;
  final String? labourName;

  const SandboxPayout({
    required this.id,
    required this.bookingId,
    required this.labourId,
    required this.amount,
    required this.status,
    this.simulated = true,
    this.holdReason,
    this.releasedAt,
    required this.createdAt,
    this.labourName,
  });

  factory SandboxPayout.fromJson(Map<String, dynamic> json) {
    final labourMap = json['labour'] as Map<String, dynamic>?;
    return SandboxPayout(
      id: json['id'] as String,
      bookingId: json['booking_id'] as String,
      labourId: json['labour_id'] as String,
      amount: (json['amount'] as num).toDouble(),
      status: json['status'] as String,
      simulated: (json['simulated'] as bool?) ?? true,
      holdReason: json['hold_reason'] as String?,
      releasedAt: json['released_at'] != null
          ? DateTime.parse(json['released_at'] as String)
          : null,
      createdAt: DateTime.parse(json['created_at'] as String),
      labourName: labourMap?['full_name'] as String?,
    );
  }

  SandboxPayout copyWith({
    String? status,
    String? holdReason,
    DateTime? releasedAt,
  }) {
    return SandboxPayout(
      id: id,
      bookingId: bookingId,
      labourId: labourId,
      amount: amount,
      status: status ?? this.status,
      simulated: simulated,
      holdReason: holdReason ?? this.holdReason,
      releasedAt: releasedAt ?? this.releasedAt,
      createdAt: createdAt,
      labourName: labourName,
    );
  }
}

/// Domain model for an admin-issued sandbox refund (`public.refunds`).
class SandboxRefund {
  final String id;
  final String paymentId;
  final String bookingId;
  final String reason;
  final String decidedBy;
  final DateTime createdAt;

  const SandboxRefund({
    required this.id,
    required this.paymentId,
    required this.bookingId,
    required this.reason,
    required this.decidedBy,
    required this.createdAt,
  });

  factory SandboxRefund.fromJson(Map<String, dynamic> json) {
    return SandboxRefund(
      id: json['id'] as String,
      paymentId: json['payment_id'] as String,
      bookingId: json['booking_id'] as String,
      reason: json['reason'] as String,
      decidedBy: json['decided_by'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
