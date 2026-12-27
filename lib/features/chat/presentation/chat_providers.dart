import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/config/supabase_config.dart';
import '../data/preview_chat_repository.dart';
import '../data/supabase_chat_repository.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

/// Provides [ChatRepository] (uses preview data in Design Preview Mode)
final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  if (EnvConfig.designPreview) {
    return PreviewChatRepository();
  }
  try {
    final supabase = ref.watch(supabaseClientProvider);
    return SupabaseChatRepository(supabase);
  } catch (_) {
    return PreviewChatRepository();
  }
});

/// Streams real-time chat messages for [jobId]
final jobChatMessagesProvider =
    StreamProvider.autoDispose.family<List<ChatMessage>, String>((ref, jobId) {
  final repo = ref.watch(chatRepositoryProvider);
  return repo.watchMessages(jobId);
});
