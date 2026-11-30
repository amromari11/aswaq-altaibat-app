import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/supabase/supabase_providers.dart';
import '../../data/assistant_repository.dart';
import '../../domain/assistant_models.dart';

final assistantRepositoryProvider = Provider<AssistantRepository>((ref) {
  return AssistantRepository(ref.watch(supabaseClientProvider));
});

/// The quick-tap starters under the chat.
const assistantStarters = [
  '🍫 سلة أشياء زاكية بـ 10 دنانير',
  '🛒 سلة مونة أساسية بـ 15 دينار',
  '🍝 مكونات طبخة اليوم',
  '🔥 شو أقوى العروض؟',
];

const assistantOfflineText = 'ما قدرت أوصل للمساعد هلأ 🙏 تأكد من الإنترنت وجرّب كمان مرة.';

class AssistantChatState {
  const AssistantChatState({this.messages = const [], this.sending = false});

  final List<ChatMessage> messages;
  final bool sending;

  AssistantChatState copyWith({List<ChatMessage>? messages, bool? sending}) =>
      AssistantChatState(messages: messages ?? this.messages, sending: sending ?? this.sending);
}

/// The conversation; kept while the app runs, so closing and reopening the
/// sheet doesn't lose it.
class AssistantChatNotifier extends StateNotifier<AssistantChatState> {
  AssistantChatNotifier(this._ref) : super(const AssistantChatState());

  final Ref _ref;

  static const historyTurns = 6;

  Future<void> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || state.sending) return;

    final history = [
      for (final m in state.messages.where((m) => !m.isError))
        {'role': m.fromUser ? 'user' : 'assistant', 'text': m.text},
    ];
    state = state.copyWith(
      messages: [...state.messages, ChatMessage(fromUser: true, text: message)],
      sending: true,
    );
    ChatMessage answer;
    try {
      final reply = await _ref.read(assistantRepositoryProvider).ask(
            message,
            history: history.length > historyTurns ? history.sublist(history.length - historyTurns) : history,
          );
      answer = ChatMessage(fromUser: false, text: reply.text, bundle: reply.bundle);
    } catch (_) {
      answer = const ChatMessage(fromUser: false, text: assistantOfflineText, isError: true);
    }
    if (!mounted) return;
    state = state.copyWith(messages: [...state.messages, answer], sending: false);
  }

  void reset() => state = const AssistantChatState();
}

final assistantChatProvider = StateNotifierProvider<AssistantChatNotifier, AssistantChatState>((ref) {
  return AssistantChatNotifier(ref);
});
