import 'dart:convert';

import 'package:ark/models/conversation.dart';
import 'package:ark/models/conversation_prompt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('guides direct follow-ups, uncertainty, and concise answers', () {
    final prompt = ConversationPromptBuilder.buildFromMessages(
      'more details',
      const [
        ConversationMessage(
          author: MessageAuthor.user,
          body: 'What causes a solar eclipse?',
        ),
        ConversationMessage(
          author: MessageAuthor.ark,
          body: 'The Moon passes between Earth and the Sun.',
        ),
        ConversationMessage(author: MessageAuthor.user, body: 'more details'),
      ],
    );

    expect(prompt, contains('Answer the newest question first'));
    expect(prompt, contains('resolve follow-ups'));
    expect(prompt, contains('Never invent facts'));
    expect(prompt, contains('State uncertainty and ask one focused question'));
    expect(prompt, contains('latest user question'));
    expect(prompt, contains('ARK: The Moon passes between Earth and the Sun.'));
  });

  test('constrains first-aid answers to the retrieved evidence', () {
    final prompt = ConversationPromptBuilder.buildFromMessages(
      'What should I do?',
      const [
        ConversationMessage(
          author: MessageAuthor.user,
          body: 'What should I do?',
        ),
      ],
      reference: 'First aid safety reference: Apply direct pressure.',
    );

    expect(prompt, contains('For high-risk emergency questions'));
    expect(prompt, contains('Do not infer a diagnosis'));
    expect(prompt, contains('appropriate local emergency authority'));
    expect(prompt, contains('Apply direct pressure.'));
    expect(
      prompt.length,
      lessThanOrEqualTo(ConversationPromptBuilder.maxPromptCharacters),
    );
  });

  test(
    'keeps complete emergency evidence passages within the prompt budget',
    () {
      final evidence =
          'Emergency knowledge reference: '
          '${'Supported first-aid detail. ' * 25}'
          'Final safety qualification and escalation instruction.';
      final prompt = ConversationPromptBuilder.buildFromMessages(
        'What should I do next?',
        const [
          ConversationMessage(
            author: MessageAuthor.user,
            body: 'The person is still unresponsive.',
          ),
          ConversationMessage(
            author: MessageAuthor.ark,
            body:
                'Call local emergency services and follow their instructions.',
          ),
          ConversationMessage(
            author: MessageAuthor.user,
            body: 'What should I do next?',
          ),
        ],
        reference: evidence,
      );

      expect(evidence.length, greaterThan(600));
      expect(
        prompt,
        contains('Final safety qualification and escalation instruction.'),
      );
      expect(prompt, contains('Answer the newest request first'));
      expect(
        prompt,
        contains('Check the full reference before saying it lacks a detail'),
      );
      expect(prompt, contains('The person is still unresponsive.'));
      expect(
        prompt.length,
        lessThanOrEqualTo(ConversationPromptBuilder.maxPromptCharacters),
      );
    },
  );

  test('keeps every current First Aid passage complete in a prompt', () async {
    final decoded = jsonDecode(
      await rootBundle.loadString('assets/modules/first_aid.en.json'),
    ) as Map<String, dynamic>;
    final passages = (decoded['passages'] as List).cast<Map<String, dynamic>>();
    var longestPassageCharacters = 0;

    for (final passage in passages) {
      final text = passage['text'] as String;
      if (text.length > longestPassageCharacters) {
        longestPassageCharacters = text.length;
      }
      final reference = 'Emergency knowledge reference: $text';
      final prompt = ConversationPromptBuilder.buildFromMessages(
        'What should I do next?',
        const [
          ConversationMessage(
            author: MessageAuthor.user,
            body: 'What should I do next?',
          ),
        ],
        reference: reference,
      );

      expect(
        prompt,
        contains(reference),
        reason: 'The full ${passage['id']} passage should reach the model.',
      );
      expect(
        prompt.length,
        lessThanOrEqualTo(ConversationPromptBuilder.maxPromptCharacters),
      );
    }

    expect(passages, hasLength(41));
    expect(longestPassageCharacters, 844);
  });

  test('keeps the smaller reference limit for non-emergency material', () {
    final evidence =
        'Local mathematics reference: '
        '${'Equation detail. ' * 60}'
        'UNIQUE_MATH_TAIL_MARKER';
    final prompt = ConversationPromptBuilder.buildFromMessages(
      'Explain the equation.',
      const [
        ConversationMessage(
          author: MessageAuthor.user,
          body: 'Explain the equation.',
        ),
      ],
      reference: evidence,
    );

    expect(prompt, isNot(contains('UNIQUE_MATH_TAIL_MARKER')));
    expect(
      prompt.length,
      lessThanOrEqualTo(ConversationPromptBuilder.maxPromptCharacters),
    );
  });

  test('preserves recent turns and compacts older conversation context', () {
    final messages = <ConversationMessage>[];
    for (var index = 0; index < 20; index++) {
      messages.add(
        ConversationMessage(
          author: MessageAuthor.user,
          body: 'Question $index: ${'context ' * 35}',
        ),
      );
      messages.add(
        ConversationMessage(
          author: MessageAuthor.ark,
          body: 'Answer $index: ${'detail ' * 35}',
        ),
      );
    }
    messages.add(
      const ConversationMessage(
        author: MessageAuthor.user,
        body: 'Follow up question',
      ),
    );

    final prompt = ConversationPromptBuilder.buildFromMessages(
      'Follow up question',
      messages,
      reference: 'Local evidence: ${'math ' * 300}',
    );

    expect(
      prompt.length,
      lessThanOrEqualTo(ConversationPromptBuilder.maxPromptCharacters),
    );
    expect(prompt, contains('Earlier conversation summary'));
    expect(prompt, contains('Question 19'));
    expect(prompt, contains('Follow up question'));
    expect(prompt, contains('Library reference'));
  });

  test('does not exceed the context limit for long questions', () {
    expect(
      () => ConversationPromptBuilder.buildFromMessages('q' * 3000, const []),
      throwsStateError,
    );
  });

  test('retry candidates keep the newest question as history shrinks', () {
    final messages = <ConversationMessage>[
      const ConversationMessage(
        author: MessageAuthor.user,
        body: 'Earlier question',
      ),
      ConversationMessage(
        author: MessageAuthor.ark,
        body: 'Earlier answer ${'detail ' * 220}',
      ),
      const ConversationMessage(
        author: MessageAuthor.user,
        body: 'What should I do next?',
      ),
    ];

    final candidates = ConversationPromptBuilder.buildRetryCandidates(
      'What should I do next?',
      messages,
    );

    expect(candidates.length, greaterThan(1));
    expect(
      candidates.every((prompt) => prompt.contains('What should I do next?')),
      isTrue,
    );
    expect(candidates.last, isNot(contains('Earlier answer')));
  });
}
