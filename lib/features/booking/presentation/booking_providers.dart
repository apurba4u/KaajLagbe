import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_booking_repository.dart';
import '../data/supabase_booking_repository.dart';
import '../domain/booking.dart';
import '../domain/booking_repository.dart';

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
