import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/presentation/widgets/language_toggle_button.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/domain/user_profile.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../labour/presentation/labour_providers.dart';
import '../../../preview/domain/preview_data.dart';
import '../job_providers.dart';

/// Job Posting Form screen for verified (approved) customers.
class PostJobScreen extends ConsumerStatefulWidget {
  final UserProfile? profile;

  const PostJobScreen({super.key, this.profile});

  @override
  ConsumerState<PostJobScreen> createState() => _PostJobScreenState();
}

class _PostJobScreenState extends ConsumerState<PostJobScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();

  String? _selectedSkillId;
  DateTime _workDate = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _startTime = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 12, minute: 0);
  bool _submitting = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _locationCtrl.dispose();
    _budgetCtrl.dispose();
    _instructionsCtrl.dispose();
    super.dispose();
  }

  String _formatTimeOfDay(TimeOfDay t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _workDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (picked != null && mounted) {
      setState(() => _workDate = picked);
    }
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(context: context, initialTime: _startTime);
    if (picked != null && mounted) {
      setState(() => _startTime = picked);
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(context: context, initialTime: _endTime);
    if (picked != null && mounted) {
      setState(() => _endTime = picked);
    }
  }

  Future<void> _submit(UserProfile activeUser) async {
    final l10n = AppLocalizations.of(context)!;
    if (activeUser.accountStatus != AccountStatus.approved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.jobApprovalRequired),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate() || _selectedSkillId == null) {
      return;
    }

    setState(() => _submitting = true);
    try {
      await ref.read(jobRepositoryProvider).createJob(
            customerId: activeUser.id,
            title: _titleCtrl.text,
            description: _descCtrl.text.isEmpty ? null : _descCtrl.text,
            skillId: _selectedSkillId!,
            location: _locationCtrl.text,
            workDate: _workDate,
            startTime: _formatTimeOfDay(_startTime),
            endTime: _formatTimeOfDay(_endTime),
            budget: double.tryParse(_budgetCtrl.text.trim()) ?? 0,
            instructions: _instructionsCtrl.text.isEmpty ? null : _instructionsCtrl.text,
          );

      ref.invalidate(myJobsProvider(activeUser.id));
      ref.invalidate(openJobsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.jobPostedSuccess),
          backgroundColor: AppColors.secondary,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isBangla = Localizations.localeOf(context).languageCode == 'bn';
    final activeUser = widget.profile ??
        ref.watch(currentUserProfileProvider).valueOrNull ??
        PreviewData.rahimCustomer;
    final isApproved = activeUser.accountStatus == AccountStatus.approved;
    final skillsAsync = ref.watch(allSkillsProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0.5,
        title: Text(
          l10n.postJobTitle,
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.onSurface,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12.0),
            child: Center(child: LanguageTogglePill()),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isApproved)
                  Container(
                    key: const Key('unapproved_post_job_banner'),
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock_outline_rounded, color: AppColors.error),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.jobApprovalRequired,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                TextFormField(
                  key: const Key('job_title_field'),
                  controller: _titleCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.jobTitleLabel,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? l10n.jobFieldRequired : null,
                ),
                const SizedBox(height: 12),

                skillsAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (skills) {
                    if (_selectedSkillId == null && skills.isNotEmpty) {
                      _selectedSkillId = skills.first.id;
                    }
                    return DropdownButtonFormField<String>(
                      initialValue: _selectedSkillId,
                      decoration: InputDecoration(
                        labelText: l10n.jobCategoryLabel,
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: skills
                          .map(
                            (s) => DropdownMenuItem<String>(
                              value: s.id,
                              child: Text(isBangla ? s.nameBn : s.name),
                            ),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _selectedSkillId = val),
                    );
                  },
                ),
                const SizedBox(height: 12),

                TextFormField(
                  key: const Key('job_location_field'),
                  controller: _locationCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.jobLocationLabel,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? l10n.jobFieldRequired : null,
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_today_rounded, size: 16),
                        label: Text(
                          _workDate.toIso8601String().split('T').first,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickStartTime,
                        icon: const Icon(Icons.schedule_rounded, size: 16),
                        label: Text(_formatTimeOfDay(_startTime)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickEndTime,
                        icon: const Icon(Icons.schedule_rounded, size: 16),
                        label: Text(_formatTimeOfDay(_endTime)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                TextFormField(
                  key: const Key('job_budget_field'),
                  controller: _budgetCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.jobBudgetLabel,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return l10n.jobFieldRequired;
                    final parsed = double.tryParse(v.trim());
                    if (parsed == null || parsed <= 0) return l10n.jobFieldRequired;
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _descCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: l10n.jobDescriptionLabel,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _instructionsCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: l10n.jobInstructionsLabel,
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 20),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    key: const Key('submit_job_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: (!isApproved || _submitting) ? null : () => _submit(activeUser),
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            l10n.jobSubmitCta,
                            style: AppTextStyles.labelLarge.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
