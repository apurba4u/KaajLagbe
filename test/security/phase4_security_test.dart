import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaajlagbe/features/labour/domain/labour_search_result.dart';
import 'package:kaajlagbe/features/preview/domain/preview_data.dart';
import 'package:kaajlagbe/features/preview/presentation/preview_providers.dart';

void main() {
  group('Phase 4 Security & Access Invariants', () {
    late String migration005;
    late String devSetupAll;

    setUpAll(() {
      migration005 = File('supabase/migrations/20261104000005_create_jobs_chat_and_search.sql')
          .readAsStringSync();
      devSetupAll = File('supabase/dev_setup_all.sql').readAsStringSync();
    });

    test('Unapproved user cannot post a job (RLS enforces approved customer)', () {
      expect(migration005, contains('Approved customers can insert jobs'));
      expect(migration005, contains("u.role = 'customer'"));
      expect(migration005, contains("u.account_status = 'approved'"));
      expect(devSetupAll, contains('Approved customers can insert jobs'));
    });

    test('search_labours RPC and repository exclude unapproved labours', () async {
      // SQL RPC check
      expect(migration005, contains('create or replace function public.search_labours'));
      expect(migration005, contains("u.role = 'labour'"));
      expect(migration005, contains("u.account_status = 'approved'"));

      // In-memory search check: Nasir (pendingVerification) must NEVER appear
      final fakeRepo = FakeLabourRepository();
      final results = await fakeRepo.searchLabours(const LabourSearchQuery());
      final ids = results.map((r) => r.labourId).toSet();

      expect(ids, contains(PreviewData.labour1Id));
      expect(ids, contains(PreviewData.labour2Id));
      expect(ids, isNot(contains(PreviewData.labour3Id)));
    });

    test('chat_messages RLS prevents third-party reads and enables Realtime', () {
      expect(migration005, contains('Sender or receiver can read chat messages'));
      expect(
        migration005,
        contains('using (sender_id = auth.uid() or receiver_id = auth.uid())'),
      );
      expect(
        migration005,
        contains('alter publication supabase_realtime add table public.chat_messages'),
      );
      expect(devSetupAll, contains('Sender or receiver can read chat messages'));
    });

    test('chat_messages RLS enforces sender_id = auth.uid() on insert', () {
      expect(migration005, contains('Approved users can send chat messages'));
      expect(migration005, contains('sender_id = auth.uid()'));
      expect(migration005, contains('receiver_id <> auth.uid()'));
      expect(devSetupAll, contains('Approved users can send chat messages'));
      expect(devSetupAll, contains('sender_id = auth.uid()'));
    });
  });
}
