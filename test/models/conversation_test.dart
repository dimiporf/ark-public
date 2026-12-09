import 'package:ark/models/conversation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConversationMessage', () {
    test('reads legacy roles and round-trips reference metadata', () {
      final message = ConversationMessage.fromJson({
        'role': 'ARK',
        'body': 'A referenced answer.',
        'reference': {
          'title': 'A source',
          'text': 'Reference content.',
          'source': 'Example source',
          'reviewedAt': '2026-01-01',
          'diagram': '',
        },
      });

      expect(message.author, MessageAuthor.ark);
      expect(message.body, 'A referenced answer.');
      expect(message.toJson()['role'], 'ARK');
      expect(message.toJson()['reference'], isNotNull);
    });

    test('accepts user role names used by saved conversation versions', () {
      for (final role in ['You', 'User', 'user']) {
        final message = ConversationMessage.fromJson({
          'role': role,
          'body': 'Question',
        });

        expect(message.author, MessageAuthor.user);
        expect(message.toJson()['role'], 'You');
      }
    });

    test('rejects messages without a text body or recognized role', () {
      expect(
        () => ConversationMessage.fromJson({'role': 'unknown', 'body': 'x'}),
        throwsFormatException,
      );
      expect(
        () => ConversationMessage.fromJson({'role': 'You', 'body': 42}),
        throwsFormatException,
      );
    });
  });

  test('keeps valid messages while discarding malformed saved entries', () {
    final thread = ConversationThread.fromJson({
      'id': 'thread-1',
      'title': 'Saved thread',
      'messages': [
        {'role': 'You', 'body': 'Question'},
        {'role': 'broken', 'body': 'Malformed message'},
        {'role': 'ARK', 'body': 'Answer'},
      ],
    });

    expect(thread.messages, hasLength(2));
    expect(thread.toJson()['title'], 'Saved thread');
  });
}
