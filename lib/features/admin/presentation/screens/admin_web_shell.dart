import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../auth/presentation/screens/phone_login_screen.dart';
import 'admin_complaints_desk_screen.dart';
import 'admin_overview_screen.dart';
import 'admin_payments_desk_screen.dart';
import 'admin_penalties_desk_screen.dart';
import 'admin_verification_desk_screen.dart';

/// Authentication gate for the Flutter Web Admin Portal (`lib/admin_main.dart`).
/// Requires an authenticated user with `role == UserRole.admin`.
/// Non-admin users see "Access Denied" and are signed out.
class AdminAuthGate extends ConsumerStatefulWidget {
  const AdminAuthGate({super.key});

  @override
  ConsumerState<AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends ConsumerState<AdminAuthGate> {
  bool _accessDenied = false;

  @override
  Widget build(BuildContext context) {
    if (_accessDenied) {
      return AdminAccessDeniedScreen(
        onBackToLogin: () {
          setState(() => _accessDenied = false);
        },
      );
    }

    final authUser = ref.watch(currentAuthUserProvider);
    if (authUser == null) {
      return const PhoneLoginScreen();
    }

    final profileAsync = ref.watch(currentUserProfileProvider);
    return profileAsync.when(
      loading: () => const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 48, color: AppColors.error),
                const SizedBox(height: 12),
                Text(err.toString(), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
                  child: const Text('Sign Out'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (profile) {
        if (profile == null) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (profile.role != UserRole.admin) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_accessDenied) {
              setState(() => _accessDenied = true);
              ref.read(authControllerProvider.notifier).signOut();
            }
          });
          return AdminAccessDeniedScreen(
            onBackToLogin: () {
              setState(() => _accessDenied = false);
            },
          );
        }

        return const AdminWebShell();
      },
    );
  }
}

/// Shown when a non-admin user attempts to log into the Admin Portal.
class AdminAccessDeniedScreen extends StatelessWidget {
  final VoidCallback onBackToLogin;

  const AdminAccessDeniedScreen({
    super.key,
    required this.onBackToLogin,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.gpp_bad_rounded,
                  size: 40,
                  color: AppColors.error,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.adminAccessDeniedTitle,
                style: AppTextStyles.headlineSmall.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.error,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.adminAccessDeniedBody,
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: onBackToLogin,
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: Text(l10n.adminBackToLogin),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Desktop Sidebar + Content shell for KaajLagbe Admin Web.
class AdminWebShell extends ConsumerStatefulWidget {
  const AdminWebShell({super.key});

  @override
  ConsumerState<AdminWebShell> createState() => _AdminWebShellState();
}

class _AdminWebShellState extends ConsumerState<AdminWebShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isWide = MediaQuery.of(context).size.width >= 720;

    final pages = [
      AdminOverviewScreen(
        showAppBar: false,
        onOpenVerificationDesk: () => setState(() => _selectedIndex = 1),
      ),
      const AdminVerificationDeskScreen(showAppBar: false),
      const AdminComplaintsDeskScreen(showAppBar: false),
      const AdminPenaltiesDeskScreen(showAppBar: false),
      const AdminPaymentsDeskScreen(showAppBar: false),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.admin_panel_settings_rounded,
                color: AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                l10n.adminPortalTitle,
                style: AppTextStyles.titleMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: Center(child: LanguageTogglePill()),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout_rounded, size: 18, color: AppColors.error),
            label: Text(
              l10n.adminSignOut,
              style: AppTextStyles.labelMedium.copyWith(color: AppColors.error),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  backgroundColor: AppColors.surface,
                  selectedIndex: _selectedIndex,
                  extended: MediaQuery.of(context).size.width >= 960,
                  selectedIconTheme: const IconThemeData(color: AppColors.primary),
                  selectedLabelTextStyle: AppTextStyles.labelMedium.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                  unselectedLabelTextStyle: AppTextStyles.labelMedium.copyWith(
                    color: AppColors.textMuted,
                  ),
                  onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                  destinations: [
                    NavigationRailDestination(
                      icon: const Icon(Icons.dashboard_outlined),
                      selectedIcon: const Icon(Icons.dashboard_rounded),
                      label: Text(l10n.adminOverview),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.assignment_ind_outlined),
                      selectedIcon: const Icon(Icons.assignment_ind_rounded),
                      label: Text(l10n.adminVerificationDesk),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.gavel_outlined),
                      selectedIcon: const Icon(Icons.gavel_rounded),
                      label: Text(l10n.complaintsNavLabel),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.block_outlined),
                      selectedIcon: const Icon(Icons.block_rounded),
                      label: Text(l10n.penaltiesNavLabel),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.payments_outlined),
                      selectedIcon: const Icon(Icons.payments_rounded),
                      label: Text(l10n.paymentsNavLabel),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, color: AppColors.outline),
                Expanded(child: pages[_selectedIndex]),
              ],
            )
          : pages[_selectedIndex],
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.dashboard_outlined),
                  selectedIcon: const Icon(Icons.dashboard_rounded),
                  label: l10n.adminOverview,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.assignment_ind_outlined),
                  selectedIcon: const Icon(Icons.assignment_ind_rounded),
                  label: l10n.adminVerificationDesk,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.gavel_outlined),
                  selectedIcon: const Icon(Icons.gavel_rounded),
                  label: l10n.complaintsNavLabel,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.block_outlined),
                  selectedIcon: const Icon(Icons.block_rounded),
                  label: l10n.penaltiesNavLabel,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.payments_outlined),
                  selectedIcon: const Icon(Icons.payments_rounded),
                  label: l10n.paymentsNavLabel,
                ),
              ],
            ),
    );
  }
}
