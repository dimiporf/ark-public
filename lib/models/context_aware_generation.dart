import 'package:flutter/services.dart';

import 'conversation.dart';
import 'conversation_prompt.dart';

typedef PromptGenerator = Future<String?> Function(String prompt);

/// Returns the generated response and the prompt that successfully fit the model.
class ContextAwareGenerationResult {
  const ContextAwareGenerationResult({
    required this.answer,
    required this.prompt,
    required this.contextRetries,
  });

  final String answer;
  final String prompt;
  final int contextRetries;
}

/// Retries only tokenizer-limit failures, preserving the newest question while
/// progressively compacting prior conversation history.
Future<ContextAwareGenerationResult> generateWithContextFallback({
  required String question,
  required List<ConversationMessage> messages,
  required PromptGenerator generate,
  String? reference,
  void Function(String prompt, int attempt)? onPromptAttempt,
  void Function(int retry)? onContextRetry,
}) async {
  final prompts = ConversationPromptBuilder.buildRetryCandidates(
    question,
    messages,
    reference: reference,
  );

  for (var index = 0; index < prompts.length; index++) {
    final prompt = prompts[index];
    try {
      onPromptAttempt?.call(prompt, index + 1);
      final answer = await generate(prompt);
      if (answer == null || answer.trim().isEmpty) {
        throw StateError('The local model returned an empty answer.');
      }
      return ContextAwareGenerationResult(
        answer: answer.trim(),
        prompt: prompt,
        contextRetries: index,
      );
    } on PlatformException catch (error) {
      if (!_isContextLimit(error) || index == prompts.length - 1) rethrow;
      onContextRetry?.call(index + 1);
    }
  }

  throw StateError('The local model could not answer this question.');
}

bool _isContextLimit(PlatformException error) {
  final message = error.message?.toLowerCase() ?? '';
  return message.contains('local model limit') ||
      message.contains('conversation is too long');
}
