import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/number_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../notification_providers.dart';
import '../screens/notifications_screen.dart';

/// Bell icon with unread count badge for Customer & Labour home AppBars
class NotificationBellButton extends ConsumerWidget {
  final String userId;

  const NotificationBellButton({
    super.key,
    required this.userId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.localeOf(context).languageCode;
    final unreadCount = ref.watch(unreadNotificationCountProvider(userId));

    final countLabel = lang == 'bn'
        ? NumberFormatter.toBengaliDigits(unreadCount > 99 ? '99+' : unreadCount)
        : (unreadCount > 99 ? '99+' : unreadCount.toString());

    return IconButton(
      key: const Key('notification_bell_button'),
      tooltip: l10n.notificationsTitle,
      onPressed: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => NotificationsScreen(userId: userId),
          ),
        );
      },
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(
            Icons.notifications_outlined,
            color: AppColors.onSurface,
            size: 24,
          ),
          if (unreadCount > 0)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                key: const Key('notification_unread_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.surface, width: 1.5),
                ),
                constraints: const BoxConstraints(minWidth: 18, minHeight: 16),
                child: Text(
                  countLabel,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
