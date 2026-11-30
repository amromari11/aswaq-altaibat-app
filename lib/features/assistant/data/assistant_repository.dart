import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/assistant_models.dart';

/// Talks to the `ai-assistant` Edge Function (backend repo,
/// `supabase/functions/ai-assistant`). The function only ever proposes
/// in-stock products at their real prices, and answers even when the AI is
/// unavailable (its own no-AI fallback).
class AssistantRepository {
  AssistantRepository(this._client);

  final SupabaseClient _client;

  static const functionName = 'ai-assistant';

  /// [history] is the conversation so far, oldest first, as
  /// `{role: "user" | "assistant", text}`.
  Future<AssistantReply> ask(String message, {List<Map<String, String>> history = const []}) async {
    final res = await _client.functions.invoke(functionName, body: {'message': message, 'history': history});
    final data = res.data;
    if (data is! Map) throw const FormatException('unexpected assistant response');
    final reply = AssistantReply.fromJson(Map<String, dynamic>.from(data));
    if (reply.text.isEmpty) throw const FormatException('empty assistant reply');
    return reply;
  }
}
