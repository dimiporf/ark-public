import 'conversation.dart';

/// Builds a bounded prompt that preserves recent turns and compresses older context.
class ConversationPromptBuilder {
  static const maxPromptCharacters = 2400;
  static const _retryHistoryBudgets = [1200, 700, 300, 0];
  static const _maxReferenceCharacters = 600;
  // Current emergency passages are at most 844 characters. Leave a small
  // margin so their safety qualifications are not cut off at the prompt edge.
  static const _maxEmergencyReferenceCharacters = 900;
  static const _maxSummaryCharacters = 420;
  static const _maxSummaryMessages = 6;
  static const _system =
      'You are ARK, an offline assistant. Answer the newest question first. Use earlier turns to resolve follow-ups and preserve stated facts. Add new information without repeating prior answers. Be concise and concrete. Never invent facts or sources. State uncertainty and ask one focused question if needed. Show equations and units for calculations. In urgent danger, give the safest immediate action and advise local emergency help. Use library evidence only when provided.\n';
  static const _evidenceSafety =
      ' For high-risk emergency questions, use only the provided emergency reference for actionable instructions. Answer the newest request first, especially a follow-up about warning signs, what to report, what to avoid, monitoring, or the next step; do not restart with generic first steps unless urgently relevant. Check the full reference before saying it lacks a detail. Do not infer a diagnosis, dose, procedure, current conditions, or emergency number. If the evidence does not answer the question, say so and direct the user to the appropriate local emergency authority.\n';
  static const _summaryHeading =
      'Earlier conversation summary (compressed; preserve these facts when relevant):\n';
  static const _historyHeading = 'Recent conversation:\n';
  static const _referenceHeading =
      'Library reference (retrieved for this question): ';
  static const _answerInstruction =
      '\nReply directly to the latest user question. Keep it brief and complete.';

  static String buildFromMessages(
    String question,
    List<ConversationMessage> messages, {
    String? reference,
    int? historyBudgetCharacters,
  }) {
    final currentIndex = messages.lastIndexWhere(
      (message) => message.isFromUser && message.body == question,
    );
    final history = currentIndex < 0
        ? messages
        : messages.take(currentIndex).toList();
    final referenceText = reference?.trim() ?? '';
    final isEmergencyReference =
        referenceText.toLowerCase().contains(
          'emergency knowledge reference:',
        ) ||
        referenceText.toLowerCase().contains('first aid');
    final systemText = isEmergencyReference
        ? '$_system$_evidenceSafety'
        : _system;
    final refFixed =
        systemText.length +
        'User: '.length +
        question.length +
        _answerInstruction.length +
        _summaryHeading.length +
        _historyHeading.length +
        _referenceHeading.length +
        1;
    final referenceLimit = isEmergencyReference
        ? _maxEmergencyReferenceCharacters
        : _maxReferenceCharacters;
    final refLength = referenceText.isEmpty
        ? 0
        : _min(
            referenceText.length,
            _min(referenceLimit, _max(0, maxPromptCharacters - refFixed)),
          );
    final refSection = refLength == 0
        ? ''
        : '$_referenceHeading${referenceText.substring(0, refLength)}\n';
    final fixedLength =
        systemText.length +
        refSection.length +
        question.length +
        'User: '.length +
        _answerInstruction.length +
        _summaryHeading.length +
        _historyHeading.length;
    final availableHistoryBudget = _max(0, maxPromptCharacters - fixedLength);
    final historyBudget = historyBudgetCharacters == null
        ? availableHistoryBudget
        : _min(availableHistoryBudget, _max(0, historyBudgetCharacters));
    final needsSummary = _totalLength(history) > historyBudget;
    final recentBudget = needsSummary
        ? _max(
            0,
            historyBudget - _summaryHeading.length - _maxSummaryCharacters,
          )
        : historyBudget;
    var newestStart = history.length;
    var used = 0;
    for (var index = history.length - 1; index >= 0; index--) {
      final length = _messageLength(history[index]);
      if (used + length > recentBudget) break;
      used += length;
      newestStart = index;
    }
    final recent = history.skip(newestStart).toList();
    final summaryBudget = _min(
      _maxSummaryCharacters,
      _max(0, historyBudget - _totalLength(recent) - _summaryHeading.length),
    );
    final output = StringBuffer(systemText);
    if (newestStart > 0) {
      final summary = _summarize(history, newestStart, summaryBudget);
      if (summary.isNotEmpty) {
        output
          ..write(_summaryHeading)
          ..write(summary)
          ..write('\n');
      }
    }
    if (recent.isNotEmpty) {
      output.write(_historyHeading);
      for (final message in recent) {
        output.writeln(
          '${message.isFromUser ? 'User' : 'ARK'}: ${message.body}',
        );
      }
    }
    if (refSection.isNotEmpty) output.write(refSection);
    final prompt = output..write('User: $question$_answerInstruction');
    final result = prompt.toString();
    if (result.length > maxPromptCharacters) {
      throw StateError(
        'The question is too long to fit the local model context.',
      );
    }
    return result;
  }

  /// Builds progressively smaller alternatives without trimming the new query.
  static List<String> buildRetryCandidates(
    String question,
    List<ConversationMessage> messages, {
    String? reference,
  }) {
    final candidates = <String>[];
    for (final historyBudget in <int?>[null, ..._retryHistoryBudgets]) {
      final prompt = buildFromMessages(
        question,
        messages,
        reference: reference,
        historyBudgetCharacters: historyBudget,
      );
      if (!candidates.contains(prompt)) candidates.add(prompt);
    }
    return candidates;
  }

  static int _messageLength(ConversationMessage message) =>
      (message.isFromUser ? 4 : 3) + message.body.length + 1;
  static int _totalLength(List<ConversationMessage> messages) =>
      messages.fold(0, (total, message) => total + _messageLength(message));
  static int _min(int a, int b) => a < b ? a : b;
  static int _max(int a, int b) => a > b ? a : b;

  static String _summarize(
    List<ConversationMessage> messages,
    int end,
    int budget,
  ) {
    final segments = <String>[];
    final start = _max(0, end - _maxSummaryMessages);
    var used = 0;
    final recentMessages = messages.skip(start).take(end - start).toList();
    for (final message in recentMessages.reversed) {
      final remaining = budget - used;
      if (remaining <= 0) break;
      final body = message.body.replaceAll('\n', ' ').trim();
      final prefix = '${message.isFromUser ? 'User' : 'ARK'}: ';
      final separatorLength = segments.isEmpty ? 0 : 3;
      final bodyLength = remaining - prefix.length - separatorLength;
      if (bodyLength <= 0) break;
      final clipped = body.length > bodyLength
          ? body.substring(0, bodyLength)
          : body;
      if (clipped.isNotEmpty) {
        final segment = '$prefix$clipped';
        segments.add(segment);
        used += segment.length + separatorLength;
      }
    }
    return segments.reversed.join(' | ');
  }
}
