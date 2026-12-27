import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

/// Supabase Realtime-backed implementation of [ChatRepository]
class SupabaseChatRepository implements ChatRepository {
  final SupabaseClient _supabase;

  SupabaseChatRepository(this._supabase);

  @override
  Stream<List<ChatMessage>> watchMessages(String jobId) {
    return _supabase
        .from('chat_messages')
        .stream(primaryKey: ['id'])
        .eq('job_id', jobId)
        .order('created_at', ascending: true)
        .map((rows) => rows.map(ChatMessage.fromJson).toList());
  }

  @override
  Future<ChatMessage> sendMessage({
    required String jobId,
    required String senderId,
    required String receiverId,
    required String body,
  }) async {
    final inserted = await _supabase
        .from('chat_messages')
        .insert({
          'job_id': jobId,
          'sender_id': senderId,
          'receiver_id': receiverId,
          'body': body.trim(),
        })
        .select()
        .single();

    return ChatMessage.fromJson(inserted);
  }
}
