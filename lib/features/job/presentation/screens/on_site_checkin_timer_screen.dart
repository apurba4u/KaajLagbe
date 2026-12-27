import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../booking/domain/work_session.dart';
import '../../../booking/presentation/booking_providers.dart';

/// On-Site QR Check-In & Live Timer screen faithfully following Stitch design `6733d4f9a5b746bb98705250e87c77a0`.
class OnSiteCheckinTimerScreen extends ConsumerStatefulWidget {
  final String? workerName;
  final String? serviceCategory;
  final String? bookingId;
  final bool isLabourView;

  const OnSiteCheckinTimerScreen({
    super.key,
    this.workerName,
    this.serviceCategory,
    this.bookingId,
    this.isLabourView = false,
  });

  @override
  ConsumerState<OnSiteCheckinTimerScreen> createState() => _OnSiteCheckinTimerScreenState();
}

class _OnSiteCheckinTimerScreenState extends ConsumerState<OnSiteCheckinTimerScreen> {
  bool _isBreakActive = false;
  bool _isSubmitting = false;
  Timer? _ticker;
  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.bookingId != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _showPreviewSnackBar(String action) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$action: Preview only (No backend action taken)'),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isBangla = Localizations.localeOf(context).languageCode == 'bn';
    final workerName = widget.workerName ?? (isBangla ? 'রফিকুল ইসলাম' : 'Rafiqul Islam');
    final service = widget.serviceCategory ?? (isBangla ? 'সিলিং ফ্যান ও সুইচবোর্ড মেরামত' : 'Ceiling Fan & Switchboard Repair');
    final bookingId = widget.bookingId ?? '#KL-849204';

    final profile = widget.bookingId != null
        ? ref.watch(currentUserProfileProvider).valueOrNull
        : null;
    final effectiveIsLabour =
        widget.isLabourView || (profile?.role == UserRole.labour);
    final sessionAsync = widget.bookingId != null
        ? ref.watch(workSessionProvider(widget.bookingId!))
        : const AsyncValue<WorkSession?>.data(null);
    final session = sessionAsync.valueOrNull;
    final checkinCode = (widget.bookingId != null && !effectiveIsLabour)
        ? ref.watch(bookingCheckinCodeProvider(widget.bookingId!)).valueOrNull
        : null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          l10n.activeTrackingTitle,
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.onSurface,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.onSurface),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 8.0),
            child: LanguageTogglePill(),
          ),
        ],
      ),
      body: SingleChildScrollView(
        key: const Key('on_site_checkin_timer_scroll_view'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Arrival Ribbon
            _buildArrivalRibbon(context, l10n, workerName),
            const SizedBox(height: 12),

            // Card 1: Identity & Security PIN Box
            _buildIdentityCard(
              context,
              l10n,
              isBangla,
              workerName,
              effectiveIsLabour: effectiveIsLabour,
              checkinCode: checkinCode,
              session: session,
            ),
            const SizedBox(height: 16),

            // Card 2: Live Work Session Timer
            _buildLiveTimerCard(
              context,
              l10n,
              isBangla,
              effectiveIsLabour: effectiveIsLabour,
              session: session,
            ),
            const SizedBox(height: 16),

            // Card 3: Booking Summary & Protection
            _buildBookingSummaryCard(context, l10n, isBangla, bookingId, service),
            const SizedBox(height: 16),

            // Card 4: Location Context Stamp
            _buildLocationStamp(context, l10n, isBangla),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildArrivalRibbon(BuildContext context, AppLocalizations l10n, String workerName) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
              color: AppColors.secondary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.workerOnSiteRibbon,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.onSecondaryContainer,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.secondary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        l10n.onSiteBadge,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: AppColors.onSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.workerArrivedVerified(workerName),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.onSecondaryContainer.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 4,
                ),
              ],
            ),
            child: const Icon(Icons.location_on_rounded, color: AppColors.secondary, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _buildIdentityCard(
    BuildContext context,
    AppLocalizations l10n,
    bool isBangla,
    String workerName, {
    required bool effectiveIsLabour,
    BookingCheckinCode? checkinCode,
    WorkSession? session,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Step & Verification Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.secondary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  isBangla ? '১' : '1',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.onSecondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      l10n.workerIdVerification,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.onSurface,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        l10n.verificationComplete,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: AppColors.secondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.fraudPreventionNotice,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),

          // Worker Identity Card Tile
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                      child: const Icon(Icons.person, color: AppColors.primary, size: 28),
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          color: AppColors.secondary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check, color: AppColors.onSecondary, size: 10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            workerName,
                            style: AppTextStyles.titleMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.onSurface,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.outline),
                            ),
                            child: Text(
                              isBangla ? 'ইলেকট্রিশিয়ান' : 'Electrician',
                              style: AppTextStyles.labelSmall.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isBangla ? 'পরিচয় যাচাই (QR/OTP)' : 'Identity check (QR/OTP)',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.secondary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '•',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                          Text(
                            isBangla ? '★ ৪.৯ (১২৪ কাজ)' : '★ 4.9 (124 jobs)',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.tertiary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Security PIN & QR Container
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      l10n.checkInPinTitle,
                      style: AppTextStyles.labelMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.onSurface,
                      ),
                    ),
                    Text(
                      l10n.activeCodeLabel,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    if (effectiveIsLabour && widget.bookingId != null && session == null)
                      SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const Key('checkin_code_field'),
                              controller: _codeController,
                              decoration: InputDecoration(
                                labelText: l10n.enterCheckinCodeLabel,
                                hintText: '739204',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton.icon(
                              key: const Key('check_in_submit_button'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.onPrimary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              onPressed: _isSubmitting
                                  ? null
                                  : () async {
                                      final code = _codeController.text.trim();
                                      if (code.isEmpty) return;
                                      setState(() => _isSubmitting = true);
                                      final messenger = ScaffoldMessenger.of(context);
                                      try {
                                        final method = code.startsWith('KAAJLAGBE:')
                                            ? 'qr'
                                            : 'otp';
                                        await ref.read(bookingRepositoryProvider).checkIn(
                                              widget.bookingId!,
                                              code,
                                              method: method,
                                            );
                                        ref.invalidate(workSessionProvider(widget.bookingId!));
                                        final profile =
                                            ref.read(currentUserProfileProvider).valueOrNull;
                                        if (profile != null) {
                                          ref.invalidate(labourBookingsProvider(profile.id));
                                        }
                                        if (mounted) {
                                          messenger.clearSnackBars();
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(l10n.checkInSuccessMsg),
                                              backgroundColor: AppColors.secondary,
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                e.toString().replaceFirst('Exception: ', ''),
                                              ),
                                              backgroundColor: AppColors.error,
                                              action: SnackBarAction(
                                                label: l10n.retryAction,
                                                textColor: Colors.white,
                                                onPressed: () async {
                                                  if (_isSubmitting) return;
                                                  setState(() => _isSubmitting = true);
                                                  try {
                                                    final method = code.startsWith('KAAJLAGBE:') ? 'qr' : 'otp';
                                                    await ref.read(bookingRepositoryProvider).checkIn(
                                                          widget.bookingId!,
                                                          code,
                                                          method: method,
                                                        );
                                                    ref.invalidate(workSessionProvider(widget.bookingId!));
                                                  } catch (_) {} finally {
                                                    if (mounted) setState(() => _isSubmitting = false);
                                                  }
                                                },
                                              ),
                                            ),
                                          );
                                        }
                                      } finally {
                                        if (mounted) setState(() => _isSubmitting = false);
                                      }
                                    },
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                              label: Text(l10n.checkInButton),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      // Digit Boxes (6-digit server OTP when live, 4-digit preview otherwise)
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final ch in (checkinCode?.otpCode ?? '7392').split(''))
                            _buildPinDigit(
                              isBangla ? NumberFormatter.toBengaliDigits(ch) : ch,
                            ),
                        ],
                      ),
                      // QR Box Indicator
                      InkWell(
                        onTap: checkinCode == null
                            ? null
                            : () {
                                showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(l10n.qrPayloadLabel),
                                    content: SelectableText(checkinCode.qrPayload),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.of(ctx).pop(),
                                        child: Text(l10n.cancel),
                                      ),
                                    ],
                                  ),
                                );
                              },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.onSurface,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.qr_code_2_rounded,
                                color: AppColors.surface,
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n.workerScanLabel,
                              style: AppTextStyles.labelSmall.copyWith(
                                color: AppColors.onSurfaceVariant,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPinDigit(String digit) {
    return Container(
      width: 32,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
          ),
        ],
      ),
      child: Text(
        digit,
        style: AppTextStyles.titleMedium.copyWith(
          color: AppColors.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildLiveTimerCard(
    BuildContext context,
    AppLocalizations l10n,
    bool isBangla, {
    required bool effectiveIsLabour,
    WorkSession? session,
  }) {
    String timerDigits;
    String timerText;

    if (widget.bookingId == null) {
      timerDigits = isBangla ? '০১:২৪:৩৫' : '01:24:35';
      timerText = isBangla ? '১ ঘণ্টা ২৪ মিনিট' : '1 hr 24 min';
    } else if (session == null) {
      timerDigits = isBangla ? '০০:০০:০০' : '00:00:00';
      timerText = l10n.waitingForCheckIn;
    } else {
      final end = session.checkoutAt ?? DateTime.now();
      final diff = end.isAfter(session.checkinAt)
          ? end.difference(session.checkinAt)
          : Duration.zero;
      final h = diff.inHours.toString().padLeft(2, '0');
      final m = (diff.inMinutes % 60).toString().padLeft(2, '0');
      final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
      final rawDigits = '$h:$m:$s';
      timerDigits = isBangla ? NumberFormatter.toBengaliDigits(rawDigits) : rawDigits;
      final hrNum = isBangla ? NumberFormatter.toBengaliDigits(diff.inHours) : '${diff.inHours}';
      final minNum = isBangla
          ? NumberFormatter.toBengaliDigits(diff.inMinutes % 60)
          : '${diff.inMinutes % 60}';
      timerText = isBangla ? '$hrNum ঘণ্টা $minNum মিনিট' : '$hrNum hr $minNum min';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step & Status Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  isBangla ? '২' : '2',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.onPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isBangla ? 'চলমান কাজের সময়' : 'Active Session Time',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.onSurface,
                          ),
                        ),
                        Text(
                          l10n.liveSessionSub,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Text(
                            l10n.workInProgressBadge,
                            style: AppTextStyles.labelSmall.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Circular Ring with Timer Display
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  SizedBox(
                    width: 140,
                    height: 140,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(140, 140),
                          painter: _CircularTimerPainter(
                            progress: 0.70,
                            ringColor: AppColors.outline,
                            progressColor: AppColors.primary,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.elapsedTimeHeader,
                              style: AppTextStyles.labelSmall.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                timerDigits,
                                style: AppTextStyles.headlineSmall.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              timerText,
                              style: AppTextStyles.labelSmall.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: AppColors.divider),
                  const SizedBox(height: 8),

                  // Metadata Scheduled & Allocated
                  Wrap(
                    alignment: WrapAlignment.spaceAround,
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      Column(
                        children: [
                          Text(
                            l10n.scheduledWindow,
                            style: AppTextStyles.labelSmall.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            isBangla ? '৩:০০ PM – ৫:০০ PM' : '3:00 PM – 5:00 PM',
                            style: AppTextStyles.labelMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.onSurface,
                            ),
                          ),
                        ],
                      ),
                      Container(width: 1, height: 28, color: AppColors.divider),
                      Column(
                        children: [
                          Text(
                            l10n.allocatedDuration,
                            style: AppTextStyles.labelSmall.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            l10n.allocatedDurationValue,
                            style: AppTextStyles.labelMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Overrun Policy Alert Notice
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.tertiaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.tertiary.withValues(alpha: 0.3)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.schedule_rounded, color: AppColors.tertiary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.overrunAlertTitle,
                        style: AppTextStyles.labelMedium.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.overrunAlertDesc,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Action Controls: Break & Complete Job
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              // Break button
              OutlinedButton.icon(
                key: const Key('take_break_button'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _isBreakActive ? AppColors.tertiaryContainer : AppColors.surface,
                  side: BorderSide(
                    color: _isBreakActive ? AppColors.tertiary : AppColors.outline,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                onPressed: () {
                  setState(() {
                    _isBreakActive = !_isBreakActive;
                  });
                  _showPreviewSnackBar(_isBreakActive ? l10n.endBreakAction : l10n.takeBreakAction);
                },
                icon: Icon(
                  Icons.coffee_rounded,
                  color: _isBreakActive ? AppColors.tertiary : AppColors.onSurface,
                  size: 18,
                ),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _isBreakActive ? l10n.endBreakAction : l10n.takeBreakAction,
                    style: AppTextStyles.labelMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: _isBreakActive ? AppColors.tertiary : AppColors.onSurface,
                    ),
                  ),
                ),
              ),

              // Complete Job Button
              ElevatedButton.icon(
                key: const Key('complete_job_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  elevation: 1,
                ),
                onPressed: widget.bookingId == null
                    ? () => _showPreviewSnackBar(l10n.completeJobAction)
                    : (effectiveIsLabour &&
                            session != null &&
                            session.status == 'active' &&
                            !_isSubmitting)
                        ? () async {
                            setState(() => _isSubmitting = true);
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              await ref
                                  .read(bookingRepositoryProvider)
                                  .checkOut(widget.bookingId!);
                              ref.invalidate(workSessionProvider(widget.bookingId!));
                              final profile =
                                  ref.read(currentUserProfileProvider).valueOrNull;
                              if (profile != null) {
                                ref.invalidate(labourBookingsProvider(profile.id));
                              }
                              if (mounted) {
                                messenger.clearSnackBars();
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(l10n.checkOutSuccessMsg),
                                    backgroundColor: AppColors.secondary,
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      e.toString().replaceFirst('Exception: ', ''),
                                    ),
                                    backgroundColor: AppColors.error,
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) setState(() => _isSubmitting = false);
                            }
                          }
                        : null,
                icon: const Icon(Icons.task_alt_rounded, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.bookingId != null && effectiveIsLabour
                        ? l10n.checkOutButton
                        : l10n.completeJobAction,
                    style: AppTextStyles.labelMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBookingSummaryCard(
    BuildContext context,
    AppLocalizations l10n,
    bool isBangla,
    String bookingId,
    String service,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isBangla ? 'বুকিং আইডি' : 'Booking ID',
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    bookingId,
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.onSurface,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.secondaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    const Icon(Icons.shield_outlined, color: AppColors.secondary, size: 14),
                    Text(
                      l10n.securePaymentProtected,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                _buildSummaryRow(
                  Icons.person_outline_rounded,
                  isBangla ? 'গ্রাহক' : 'Customer',
                  isBangla ? 'তানভীর আহমেদ (ধানমন্ডি ৮/এ)' : 'Tanvir Ahmed (Dhanmondi 8/A)',
                ),
                const SizedBox(height: 8),
                _buildSummaryRow(
                  Icons.handyman_outlined,
                  isBangla ? 'সেবার ধরন' : 'Service',
                  service,
                ),
                const SizedBox(height: 8),
                _buildSummaryRow(
                  Icons.payments_outlined,
                  isBangla ? 'প্রাথমিক রেট' : 'Base Rate',
                  isBangla ? '৳৬৫০ / ২ ঘণ্টা সেশন' : '৳650 / 2 Hour Session',
                  valueColor: AppColors.primary,
                  isBold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Help / Complaint Fast Action Buttons
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('help_dispute_button'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.errorContainer.withValues(alpha: 0.3),
                  side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                ),
                onPressed: () => _showPreviewSnackBar(l10n.helpDisputeAction),
                icon: const Icon(Icons.report_problem_outlined, color: AppColors.error, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    l10n.helpDisputeAction,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: AppColors.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.filledTonal(
                    onPressed: () => _showPreviewSnackBar('Helpline Call'),
                    icon: const Icon(Icons.call_rounded, size: 18),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    onPressed: () => _showPreviewSnackBar('Share Location'),
                    icon: const Icon(Icons.share_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.bodySmall.copyWith(
              color: valueColor ?? AppColors.onSurface,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLocationStamp(
    BuildContext context,
    AppLocalizations l10n,
    bool isBangla,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.pin_drop_rounded, color: AppColors.primary, size: 24),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.gps_fixed_rounded, color: AppColors.secondary, size: 12),
                    Text(
                      l10n.liveGeoFenceActive,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  isBangla ? 'রোড ৮/এ, ধানমন্ডি, ঢাকা' : 'Road 8/A, Dhanmondi, Dhaka',
                  style: AppTextStyles.titleMedium.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.onSurface,
                  ),
                ),
                Text(
                  l10n.workerInsideBoundary,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CircularTimerPainter extends CustomPainter {
  final double progress;
  final Color ringColor;
  final Color progressColor;

  _CircularTimerPainter({
    required this.progress,
    required this.ringColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 8.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    // Background ring
    final bgPaint = Paint()
      ..color = ringColor
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, bgPaint);

    // Active progress arc
    final progressPaint = Paint()
      ..color = progressColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final sweepAngle = 2 * math.pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CircularTimerPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.progressColor != progressColor;
  }
}
