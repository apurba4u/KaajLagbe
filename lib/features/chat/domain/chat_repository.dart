import 'chat_message.dart';

/// Contract for real-time job-linked chat between customer and labour
abstract class ChatRepository {
  /// Streams messages for [jobId] ordered oldest-first (RLS restricts to sender/receiver)
  Stream<List<ChatMessage>> watchMessages(String jobId);

  /// Sends a new chat message for [jobId] from [senderId] to [receiverId]
  Future<ChatMessage> sendMessage({
    required String jobId,
    required String senderId,
    required String receiverId,
    required String body,
  });
}
