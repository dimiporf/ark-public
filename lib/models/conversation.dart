enum MessageAuthor { user, ark }

class ConversationMessage {
  const ConversationMessage({
    required this.author,
    required this.body,
    this.reference,
  });

  final MessageAuthor author;
  final String body;
  final Map<String, dynamic>? reference;

  bool get isFromUser => author == MessageAuthor.user;

  factory ConversationMessage.fromJson(Map<String, dynamic> json) {
    final rawAuthor = json['role'];
    final author = switch (rawAuthor) {
      'You' || 'User' || 'user' => MessageAuthor.user,
      'ARK' || 'assistant' => MessageAuthor.ark,
      _ => throw const FormatException('Unknown conversation message role.'),
    };
    final body = json['body'];
    if (body is! String) {
      throw const FormatException('Conversation message body must be text.');
    }

    final rawReference = json['reference'];
    return ConversationMessage(
      author: author,
      body: body,
      reference: rawReference is Map<String, dynamic> ? rawReference : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'role': isFromUser ? 'You' : 'ARK',
    'body': body,
    if (reference != null) 'reference': reference,
  };
}

class ConversationThread {
  ConversationThread({
    required this.id,
    required this.title,
    List<ConversationMessage>? messages,
  }) : messages = messages ?? [];

  final String id;
  String title;
  final List<ConversationMessage> messages;

  factory ConversationThread.create() => ConversationThread(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    title: 'New conversation',
  );

  factory ConversationThread.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final title = json['title'];
    final rawMessages = json['messages'];
    if (id is! String || title is! String || rawMessages is! List) {
      throw const FormatException('Invalid saved conversation.');
    }

    final messages = <ConversationMessage>[];
    for (final rawMessage in rawMessages) {
      if (rawMessage is Map<String, dynamic>) {
        try {
          messages.add(ConversationMessage.fromJson(rawMessage));
        } on FormatException {
          // Ignore malformed messages while keeping the rest of the thread.
        }
      }
    }

    return ConversationThread(id: id, title: title, messages: messages);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'messages': messages.map((message) => message.toJson()).toList(),
  };
}
