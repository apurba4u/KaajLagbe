import 'dart:async';
import '../../preview/domain/preview_data.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

/// In-memory preview implementation of [ChatRepository]
class PreviewChatRepository implements ChatRepository {
  final _controller = StreamController<List<ChatMessage>>.broadcast();
  final List<ChatMessage> _messages = [
    ChatMessage(
      id: 'msg-1',
      jobId: '10000000-0000-0000-0000-000000000001',
      senderId: PreviewData.labour1Id,
      receiverId: PreviewData.customer1Id,
      body: 'আসসালামু আলাইকুম স্যার। আমি ৩টার মধ্যে মিরপুর ১০ এ পৌঁছাব।',
      createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
    ),
    ChatMessage(
      id: 'msg-2',
      jobId: '10000000-0000-0000-0000-000000000001',
      senderId: PreviewData.customer1Id,
      receiverId: PreviewData.labour1Id,
      body: 'ওয়ালাইকুম আসসালাম। ফ্যান রেগুলেটরটাও একটু চেক করে দিয়েন।',
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
    ),
  ];

  @override
  Stream<List<ChatMessage>> watchMessages(String jobId) async* {
    yield _messages.where((m) => m.jobId == jobId).toList();
    yield* _controller.stream.map(
      (list) => list.where((m) => m.jobId == jobId).toList(),
    );
  }

  @override
  Future<ChatMessage> sendMessage({
    required String jobId,
    required String senderId,
    required String receiverId,
    required String body,
  }) async {
    final msg = ChatMessage(
      id: 'msg-${DateTime.now().millisecondsSinceEpoch}',
      jobId: jobId,
      senderId: senderId,
      receiverId: receiverId,
      body: body.trim(),
      createdAt: DateTime.now(),
    );
    _messages.add(msg);
    _controller.add(List.unmodifiable(_messages));
    return msg;
  }
}
