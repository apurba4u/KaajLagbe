import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../booking/domain/booking.dart';
import '../../../booking/presentation/booking_providers.dart';
import '../../../chat/presentation/screens/chat_agreement_screen.dart';
import '../../../dispute/presentation/screens/dispute_submission_screen.dart';
import '../../../job/presentation/screens/on_site_checkin_timer_screen.dart';
import '../../../labour/presentation/labour_providers.dart';

/// Customer Bookings & Tracking screen faithfully following Stitch design `bb37894de08b43d09d4e6091244ea6a6`.
class CustomerBookingsScreen extends ConsumerStatefulWidget {
  const CustomerBookingsScreen({super.key});

  @override
  ConsumerState<CustomerBookingsScreen> createState() => _CustomerBookingsScreenState();
}

class _CustomerBookingsScreenState extends ConsumerState<CustomerBookingsScreen> {
  int _selectedTabIndex = 1; // Default to 'In Progress'
  bool _isVoting = false;

  void _showPreviewOnlySnackBar(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.previewOnlyMessage),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.onSurface,
      ),
    );
  }

  Future<void> _showVoteDialog(
    BuildContext context, {
    required AppLocalizations l10n,
    required bool isBangla,
    required Booking booking,
  }) async {
    final skillLabel = isBangla
        ? (booking.skillNameBn ?? booking.skillName ?? '')
        : (booking.skillName ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.rateThisWorker),
        content: Text(
          '${booking.labourName ?? l10n.verifiedWorkerBadge}${skillLabel.isNotEmpty ? ' • $skillLabel' : ''}',
        ),
        actions: [
          OutlinedButton.icon(
            key: const Key('vote_negative_btn'),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _submitVote(context, l10n: l10n, booking: booking, vote: 'negative');
            },
            icon: const Icon(Icons.thumb_down_outlined, color: AppColors.error, size: 16),
            label: Text(l10n.voteNegative),
          ),
          ElevatedButton.icon(
            key: const Key('vote_positive_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.secondary,
              foregroundColor: AppColors.onSecondary,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _submitVote(context, l10n: l10n, booking: booking, vote: 'positive');
            },
            icon: const Icon(Icons.thumb_up_outlined, size: 16),
            label: Text(l10n.votePositive),
          ),
        ],
      ),
    );
  }

  Future<void> _submitVote(
    BuildContext context, {
    required AppLocalizations l10n,
    required Booking booking,
    required String vote,
  }) async {
    if (_isVoting) return;
    _isVoting = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(bookingRepositoryProvider).castSkillVote(
            bookingId: booking.id,
            skillId: booking.skillId!,
            vote: vote,
          );
      ref.invalidate(labourSkillsStreamProvider(booking.labourId));
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.voteSubmittedSuccess),
            backgroundColor: AppColors.secondary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: AppColors.error,
            action: SnackBarAction(
              label: l10n.retryAction,
              textColor: Colors.white,
              onPressed: () => _submitVote(
                context,
                l10n: l10n,
                booking: booking,
                vote: vote,
              ),
            ),
          ),
        );
      }
    } finally {
      _isVoting = false;
    }
  }

  void _openChatScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ChatAgreementScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isBangla = Localizations.localeOf(context).languageCode == 'bn';
    final activeUser = ref.watch(currentUserProfileProvider).valueOrNull;
    final liveBookingsAsync = activeUser != null
        ? ref.watch(customerBookingsProvider(activeUser.id))
        : null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.onSurface),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          l10n.myBookingsTitle,
          style: AppTextStyles.headlineSmall.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: LanguageTogglePill(),
          ),
          SizedBox(width: 8),
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.primaryContainer,
              child: Icon(Icons.person, size: 20, color: AppColors.primary),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        key: const Key('customer_bookings_scroll_view'),
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Header with Stats & Actions
            _buildHeader(isBangla: isBangla, l10n: l10n),

            const SizedBox(height: 10),

            // 2. Segmented Status Filter Tabs
            _buildStatusTabs(isBangla: isBangla, l10n: l10n),

            const SizedBox(height: 14),

            // 3. Tab Contents
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (liveBookingsAsync != null)
                    liveBookingsAsync.when(
                      data: (bookings) {
                        if (bookings.isEmpty) return const SizedBox.shrink();
                        return _buildLiveBookingsSection(
                          context: context,
                          bookings: bookings,
                          customerId: activeUser!.id,
                          isBangla: isBangla,
                          l10n: l10n,
                        );
                      },
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (_, _) => const SizedBox.shrink(),
                    ),

                  // Primary Active / In Progress Card
                  _buildInProgressCard(isBangla: isBangla, l10n: l10n),

                  const SizedBox(height: 20),

                  // Next Scheduled Work Section
                  _buildNextScheduledSection(isBangla: isBangla, l10n: l10n),

                  const SizedBox(height: 20),

                  // Past Completed Service History
                  _buildCompletedHistorySection(isBangla: isBangla, l10n: l10n),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveBookingsSection({
    required BuildContext context,
    required List<Booking> bookings,
    required String customerId,
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final booking in bookings) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: booking.status == 'confirmed'
                    ? AppColors.secondary.withValues(alpha: 0.4)
                    : AppColors.outline.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        booking.labourName ?? l10n.verifiedWorkerBadge,
                        style: AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: booking.status == 'confirmed'
                            ? AppColors.secondaryContainer
                            : AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        booking.status.toUpperCase(),
                        style: AppTextStyles.labelSmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: booking.status == 'confirmed'
                              ? AppColors.secondary
                              : AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${booking.workDate.toIso8601String().split('T').first} • ${booking.startTime}-${booking.endTime} • ${NumberFormatter.formatCurrency(booking.wage, languageCode: isBangla ? 'bn' : 'en')}',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (booking.status == 'pending' || booking.status == 'confirmed')
                      OutlinedButton(
                        onPressed: () async {
                          await ref.read(bookingRepositoryProvider).cancelBooking(booking.id);
                          ref.invalidate(customerBookingsProvider(customerId));
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(color: AppColors.error),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                        child: Text(l10n.cancel),
                      ),
                    if (booking.status == 'confirmed' || booking.status == 'in_progress') ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => OnSiteCheckinTimerScreen(
                                bookingId: booking.id,
                                workerName: booking.labourName,
                                serviceCategory: isBangla
                                    ? (booking.skillNameBn ?? booking.skillName)
                                    : booking.skillName,
                                isLabourView: false,
                              ),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.onPrimary,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 15),
                        label: Text(l10n.liveSessionButton),
                      ),
                    ],
                    if (booking.status == 'completed' && booking.skillId != null) ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        key: Key('rate_worker_btn_${booking.id}'),
                        onPressed: () => _showVoteDialog(
                          context,
                          l10n: l10n,
                          isBangla: isBangla,
                          booking: booking,
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.secondary,
                          foregroundColor: AppColors.onSecondary,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        icon: const Icon(Icons.thumb_up_alt_outlined, size: 15),
                        label: Text(l10n.rateThisWorker),
                      ),
                    ],
                    if (booking.status == 'completed' ||
                        booking.status == 'in_progress' ||
                        booking.status == 'disputed') ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => DisputeSubmissionScreen(
                                bookingId: booking.id,
                                workerName: booking.labourName,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.flag_outlined, size: 15),
                        label: Text(l10n.reportIssueButton),
                      ),
                    ],
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ChatAgreementScreen(
                              jobId: booking.jobId,
                              receiverId: booking.labourId,
                              currentUserId: customerId,
                              workerName: booking.labourName,
                              totalAmount: booking.wage.toInt(),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15),
                      label: Text(l10n.directChatTitle),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHeader({
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.myBookingsTitle,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        l10n.totalBookingsCount(isBangla ? NumberFormatter.toBengaliDigits(11) : '11'),
                        style: AppTextStyles.labelSmall.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.myBookingsSub,
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.tune, size: 20, color: AppColors.onSurfaceVariant),
                onPressed: () => _showPreviewOnlySnackBar(context),
              ),
              IconButton(
                icon: const Icon(Icons.help_outline, size: 20, color: AppColors.onSurfaceVariant),
                onPressed: () => _showPreviewOnlySnackBar(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusTabs({
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    final tabs = [
      {'label': l10n.tabUpcoming, 'count': isBangla ? '২' : '2'},
      {'label': l10n.tabInProgress, 'count': isBangla ? '১' : '1'},
      {'label': l10n.tabCompleted, 'count': isBangla ? '৮' : '8'},
      {'label': l10n.tabCancelled, 'count': isBangla ? '১' : '1'},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final tab = tabs[index];
          final isSelected = _selectedTabIndex == index;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => setState(() => _selectedTabIndex = index),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.primary : AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.outline,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.25),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab['label']!,
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? AppColors.onPrimary : AppColors.onSurface,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.onPrimary : AppColors.outline.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tab['count']!,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? AppColors.primary : AppColors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildInProgressCard({
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Status Badge & Booking ID
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.secondaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.secondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        isBangla ? 'কাজ চলছে' : 'In Progress',
                        style: AppTextStyles.labelSmall.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.onSecondaryContainer,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '#KL-849204',
                style: AppTextStyles.labelSmall.copyWith(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Title & Service Icon
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isBangla ? 'সিলিং ফ্যান ও সুইচ বোর্ড মেরামত' : 'Ceiling Fan & Switch Board Repair',
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Ceiling Fan & Switch Board Repair',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.bolt, color: AppColors.primary, size: 22),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Worker Profile Snippet
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.outline.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const CircleAvatar(
                      radius: 20,
                      backgroundColor: AppColors.outline,
                      child: Icon(Icons.person, size: 24, color: AppColors.onSurfaceVariant),
                    ),
                    Positioned(
                      bottom: -2,
                      right: -2,
                      child: Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: const BoxDecoration(
                          color: AppColors.secondary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.verified, size: 10, color: AppColors.onSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isBangla ? 'রফিকুল ইসলাম' : 'Rafiqul Islam',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: AppColors.outline),
                            ),
                            child: const Text(
                              'Lv. 3',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star, size: 12, color: AppColors.tertiary),
                              const SizedBox(width: 2),
                              Text(
                                isBangla ? '৪.৯' : '4.9',
                                style: AppTextStyles.labelSmall.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.tertiary,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            isBangla ? 'NID ভেরিফায়েড' : 'NID Verified',
                            style: AppTextStyles.labelSmall.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.secondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.call, color: AppColors.secondary, size: 20),
                  onPressed: () => _showPreviewOnlySnackBar(context),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Schedule & Elapsed Time
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  const Icon(Icons.schedule, size: 14, color: AppColors.primary),
                  Text(
                    isBangla ? 'আজ ৩:০০ PM - ৫:০০ PM' : 'Today 3:00 PM - 5:00 PM',
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  const Icon(Icons.timelapse, size: 14, color: AppColors.tertiary),
                  Text(
                    l10n.elapsedTimeLabel(isBangla ? '১ ঘণ্টা ২৪ মিনিট' : '1h 24m'),
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.tertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Location
          Row(
            children: [
              const Icon(Icons.location_on, size: 14, color: AppColors.secondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'মিরপুর ১০, ঢাকা (House 42, Road 7)',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Bill & Protection Banner (Secure Payment Protected)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.outline.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isBangla ? 'মোট প্রদেয় বিল' : 'Total Bill',
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 9.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isBangla
                              ? '৳${NumberFormatter.toBengaliDigits(735)}'
                              : '৳735',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          '/${l10n.fixedRateBadge}',
                          style: AppTextStyles.labelSmall.copyWith(
                            fontSize: 9.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.shield, size: 12, color: AppColors.secondary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l10n.securePaymentProtected,
                          style: AppTextStyles.labelSmall.copyWith(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.onSecondaryContainer,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Action Buttons: Live Tracking & Chat
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: const Key('live_tracking_btn'),
                  onPressed: () => _showPreviewOnlySnackBar(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.fmd_good, size: 16, color: AppColors.onPrimary),
                        const SizedBox(width: 6),
                        Text(
                          l10n.liveTrackingAction,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: AppColors.onPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const Key('booking_chat_btn'),
                  onPressed: _openChatScreen,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.secondary,
                    side: const BorderSide(color: AppColors.secondary),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.chat_bubble_outline, size: 16, color: AppColors.secondary),
                        const SizedBox(width: 6),
                        Text(
                          l10n.chatCallAction,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: AppColors.secondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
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

  Widget _buildNextScheduledSection({
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(Icons.calendar_today, size: 16, color: AppColors.tertiary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.nextScheduledWorkTitle,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: () => _showPreviewOnlySnackBar(context),
              child: Text(
                l10n.viewAllBookings(isBangla ? NumberFormatter.toBengaliDigits(2) : '2'),
                style: AppTextStyles.labelSmall.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 1),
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.tertiaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isBangla ? 'অনুমোদিত / অপেক্ষমাণ' : 'Confirmed / Pending',
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.onTertiaryContainer,
                      ),
                    ),
                  ),
                  Text(
                    '#KL-851092',
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isBangla ? 'ফুল হাউস ডিপ ক্লিনিং' : 'Full House Deep Cleaning',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Deep House Cleaning (3 Rooms, Kitchen)',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontSize: 10,
                            color: AppColors.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.secondaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.cleaning_services, color: AppColors.secondary, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.outline,
                    child: Icon(Icons.person, size: 20, color: AppColors.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isBangla ? 'মোছাঃ সালমা বেগম' : 'Salma Begum',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          isBangla ? 'Cleaning Pro • ★ 4.8 (৬৪ কাজ)' : 'Cleaning Pro • ★ 4.8 (64 jobs)',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontSize: 10,
                            color: AppColors.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    isBangla
                        ? '৳${NumberFormatter.toBengaliDigits(1200)}'
                        : '৳1,200',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.outline.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.event, size: 14, color: AppColors.tertiary),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        isBangla
                            ? 'আগামীকাল সকাল ১০:০০ AM - ১:০০ PM'
                            : 'Tomorrow 10:00 AM - 1:00 PM',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      isBangla ? 'নিশ্চিত বুকিং' : 'Confirmed',
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 9.5,
                        color: AppColors.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => _showPreviewOnlySnackBar(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.outline.withValues(alpha: 0.5),
                        foregroundColor: AppColors.onSurface,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        l10n.viewDetailsAction,
                        style: AppTextStyles.labelSmall.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurface,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => _showPreviewOnlySnackBar(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.outline.withValues(alpha: 0.5),
                        foregroundColor: AppColors.onSurface,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        l10n.rescheduleAction,
                        style: AppTextStyles.labelSmall.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedHistorySection({
    required bool isBangla,
    required AppLocalizations l10n,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline, size: 16, color: AppColors.secondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isBangla ? 'সম্পন্ন সেবাসমূহ' : 'Completed Services',
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: () => _showPreviewOnlySnackBar(context),
              child: Text(
                isBangla ? 'ইতিহাস দেখুন' : 'Full History',
                style: AppTextStyles.labelSmall.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 1),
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isBangla ? 'সম্পন্ন' : 'Completed',
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                  Text(
                    '#KL-832910',
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isBangla ? 'প্লাম্বিং পাইপলাইন লিকেজ মেরামত' : 'Plumbing Pipeline Leak Repair',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    isBangla
                        ? '৳${NumberFormatter.toBengaliDigits(550)}'
                        : '৳550',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isBangla
                    ? 'কর্মী: মোখলেসুর রহমান • ১৮ অক্টো ২০২৪'
                    : 'Worker: Mokhlesur Rahman • 18 Oct 2024',
                style: AppTextStyles.bodySmall.copyWith(
                  fontSize: 10.5,
                  color: AppColors.textMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => _showPreviewOnlySnackBar(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  isBangla ? 'রেটিং ও রিভিউ দিন' : 'Rate & Review',
                  style: AppTextStyles.labelSmall.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
