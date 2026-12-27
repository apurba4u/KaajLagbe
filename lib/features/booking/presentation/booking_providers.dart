import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_booking_repository.dart';
import '../data/supabase_booking_repository.dart';
import '../domain/booking.dart';
import '../domain/booking_repository.dart';
import '../domain/work_session.dart';

/// Provides [BookingRepository] (uses preview data in Design Preview Mode)
final bookingRepositoryProvider = Provider<BookingRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewBookingRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabaseBookingRepository(supabase);
  } catch (_) {
    return PreviewBookingRepository();
  }
});

/// Fetches bookings for [customerId]
final customerBookingsProvider =
    FutureProvider.autoDispose.family<List<Booking>, String>((ref, customerId) async {
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.getCustomerBookings(customerId);
});

/// Fetches bookings for [labourId]
final labourBookingsProvider =
    FutureProvider.autoDispose.family<List<Booking>, String>((ref, labourId) async {
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.getLabourBookings(labourId);
});

/// Fetches the customer-only check-in OTP & QR payload for [bookingId]
final bookingCheckinCodeProvider =
    FutureProvider.autoDispose.family<BookingCheckinCode?, String>((ref, bookingId) async {
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.getCheckinCode(bookingId);
});

/// Fetches the active or completed work session for [bookingId]
final workSessionProvider =
    FutureProvider.autoDispose.family<WorkSession?, String>((ref, bookingId) async {
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.getWorkSession(bookingId);
});
