import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/core/constants/app_constants.dart';
import 'package:kaajlagbe/features/auth/domain/user_profile.dart';
import 'package:kaajlagbe/features/job/domain/job_post.dart';
import 'package:kaajlagbe/features/job/domain/job_repository.dart';
import 'package:kaajlagbe/features/job/presentation/job_providers.dart';
import 'package:kaajlagbe/features/job/presentation/screens/my_jobs_screen.dart';
import 'package:kaajlagbe/features/job/presentation/screens/post_job_screen.dart';
import 'package:kaajlagbe/features/labour/domain/labour_repository.dart';
import 'package:kaajlagbe/features/labour/domain/skill.dart';
import 'package:kaajlagbe/features/labour/presentation/labour_providers.dart';
import 'package:kaajlagbe/l10n/app_localizations.dart';
import 'package:mocktail/mocktail.dart';

class MockJobRepository extends Mock implements JobRepository {}

class MockLabourRepository extends Mock implements LabourRepository {}

void main() {
  late MockJobRepository mockJobRepo;
  late MockLabourRepository mockLabourRepo;

  final now = DateTime(2026, 11, 17, 12, 0);
  final approvedCustomer = UserProfile(
    id: 'cust-1',
    phone: '+8801700000001',
    fullName: 'Rahim Uddin',
    role: UserRole.customer,
    accountStatus: AccountStatus.approved,
    createdAt: now,
    updatedAt: now,
  );
  final unapprovedCustomer = UserProfile(
    id: 'cust-2',
    phone: '+8801700000099',
    fullName: 'Pending Customer',
    role: UserRole.customer,
    accountStatus: AccountStatus.pendingVerification,
    createdAt: now,
    updatedAt: now,
  );

  final sampleSkills = [
    const Skill(id: 'skill-elec', name: 'Electrician', nameBn: 'ইলেকট্রিশিয়ান'),
  ];

  final sampleJob = JobPost(
    id: 'job-1',
    customerId: 'cust-1',
    title: 'Ceiling Fan Repair',
    skillId: 'skill-elec',
    skillName: 'Electrician',
    skillNameBn: 'ইলেকট্রিশিয়ান',
    location: 'Mirpur 10',
    workDate: now.add(const Duration(days: 1)),
    startTime: '10:00',
    endTime: '12:00',
    budget: 700,
    status: 'open',
    createdAt: now,
  );

  setUp(() {
    mockJobRepo = MockJobRepository();
    mockLabourRepo = MockLabourRepository();
    when(() => mockLabourRepo.getSkills()).thenAnswer((_) async => sampleSkills);
    when(() => mockJobRepo.getMyJobs('cust-1')).thenAnswer((_) async => [sampleJob]);
    when(
      () => mockJobRepo.createJob(
        customerId: any(named: 'customerId'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        skillId: any(named: 'skillId'),
        location: any(named: 'location'),
        workDate: any(named: 'workDate'),
        startTime: any(named: 'startTime'),
        endTime: any(named: 'endTime'),
        budget: any(named: 'budget'),
        instructions: any(named: 'instructions'),
      ),
    ).thenAnswer((_) async => sampleJob);
  });

  Widget wrap(Widget child, {Locale locale = const Locale('en')}) {
    return ProviderScope(
      overrides: [
        jobRepositoryProvider.overrideWithValue(mockJobRepo),
        labourRepositoryProvider.overrideWithValue(mockLabourRepo),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: child,
      ),
    );
  }

  group('Task 4.1 Job Posting & My Jobs Tests', () {
    testWidgets('Unapproved customer sees lock banner and submit button is disabled',
        (tester) async {
      await tester.pumpWidget(wrap(PostJobScreen(profile: unapprovedCustomer)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('unapproved_post_job_banner')), findsOneWidget);
      final btn = tester.widget<ElevatedButton>(find.byKey(const Key('submit_job_button')));
      expect(btn.onPressed, isNull);
    });

    testWidgets('Approved customer can fill and submit a job', (tester) async {
      await tester.pumpWidget(wrap(PostJobScreen(profile: approvedCustomer)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('job_title_field')), 'Ceiling Fan Repair');
      await tester.enterText(find.byKey(const Key('job_location_field')), 'Mirpur 10');
      await tester.enterText(find.byKey(const Key('job_budget_field')), '700');

      final submitBtn = find.byKey(const Key('submit_job_button'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      verify(
        () => mockJobRepo.createJob(
          customerId: 'cust-1',
          title: 'Ceiling Fan Repair',
          description: null,
          skillId: 'skill-elec',
          location: 'Mirpur 10',
          workDate: any(named: 'workDate'),
          startTime: any(named: 'startTime'),
          endTime: any(named: 'endTime'),
          budget: 700.0,
          instructions: null,
        ),
      ).called(1);
    });

    testWidgets('MyJobsScreen displays posted jobs without overflow at 320px in Bangla',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrap(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: MyJobsScreen(profile: approvedCustomer),
          ),
          locale: const Locale('bn'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ceiling Fan Repair'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
