import 'package:ark/models/context_aware_generation.dart';
import 'package:ark/models/conversation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('retries tokenizer-limit errors with a smaller prompt', () async {
    final prompts = <String>[];
    final retryStatuses = <int>[];
    final messages = <ConversationMessage>[
      const ConversationMessage(
        author: MessageAuthor.user,
        body: 'Earlier question',
      ),
      ConversationMessage(
        author: MessageAuthor.ark,
        body: 'Useful detail ${'answer ' * 180}',
      ),
      const ConversationMessage(
        author: MessageAuthor.user,
        body: 'Follow up question',
      ),
    ];

    final result = await generateWithContextFallback(
      question: 'Follow up question',
      messages: messages,
      generate: (prompt) async {
        prompts.add(prompt);
        if (prompts.length < 3) {
          throw PlatformException(
            code: 'inference_failed',
            message: 'This question and its recent context exceed the local model limit.',
          );
        }
        return '  Keep the person warm and call for help.  ';
      },
      onContextRetry: retryStatuses.add,
    );

    expect(prompts, hasLength(3));
    expect(prompts[0].length, greaterThan(prompts[1].length));
    expect(prompts[1].length, greaterThan(prompts[2].length));
    expect(result.prompt, prompts.last);
    expect(result.prompt, contains('Follow up question'));
    expect(result.answer, 'Keep the person warm and call for help.');
    expect(result.contextRetries, 2);
    expect(retryStatuses, [1, 2]);
  });

  test('does not retry unrelated inference failures', () async {
    var attempts = 0;
    await expectLater(
      generateWithContextFallback(
        question: 'A short question',
        messages: const [
          ConversationMessage(
            author: MessageAuthor.user,
            body: 'A short question',
          ),
        ],
        generate: (_) async {
          attempts++;
          throw PlatformException(
            code: 'model_missing',
            message: 'The local model is missing.',
          );
        },
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(attempts, 1);
  });
}
