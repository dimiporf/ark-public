package org.ark.mvp;

import java.util.Collections;
import java.util.List;

/** Builds the bounded prompt sent to the on-device language model. */
final class ConversationPromptBuilder {
  private static final int MAX_PROMPT_CHARS = 2_400;
  private static final int MAX_REFERENCE_CHARS = 600;
  private static final int MAX_SUMMARY_CHARS = 420;
  private static final int MAX_SUMMARY_MESSAGES = 6;
  private static final String SYSTEM_INSTRUCTIONS =
      "You are ARK, a helpful offline assistant. Answer in plain English. Answer the newest"
          + " question directly, using relevant details from the full conversation. For follow-ups,"
          + " add useful information without repeating earlier answers. Be clear about uncertainty."
          + " Claim Library support only when a reference is provided. For risky questions,"
          + " prioritize immediate safety, emergency help, and ask for essential details.\n";
  private static final String ANSWER_INSTRUCTION =
      "\nAnswer the user’s question using the context above.";
  private static final String SUMMARY_HEADING =
      "Earlier conversation summary (compressed; preserve these facts when relevant):\n";
  private static final String HISTORY_HEADING = "Recent conversation:\n";
  private static final String REFERENCE_HEADING =
      "Library reference (retrieved for this question): ";

  private ConversationPromptBuilder() {}

  static String build(String question, List<Message> history, Reference reference) {
    if (question == null) {
      throw new IllegalArgumentException("Question must not be null.");
    }

    List<Message> safeHistory = history == null ? Collections.emptyList() : history;
    String referenceSection = buildReferenceSection(reference, question);
    int historyBudget = calculateHistoryBudget(question, referenceSection);
    boolean historyNeedsCompaction = totalLength(safeHistory) > historyBudget;
    int recentBudget =
        historyNeedsCompaction
            ? Math.max(0, historyBudget - SUMMARY_HEADING.length() - MAX_SUMMARY_CHARS)
            : historyBudget;
    int newestStart = findNewestStart(safeHistory, recentBudget);
    int recentLength = totalLength(safeHistory.subList(newestStart, safeHistory.size()));
    int summaryBudget =
        Math.min(
            MAX_SUMMARY_CHARS,
            Math.max(0, historyBudget - recentLength - SUMMARY_HEADING.length()));

    StringBuilder prompt = new StringBuilder(SYSTEM_INSTRUCTIONS);
    if (newestStart > 0) {
      String summary = summarize(safeHistory, newestStart, summaryBudget);
      if (!summary.isEmpty()) {
        prompt.append(SUMMARY_HEADING).append(summary).append('\n');
      }
    }
    if (newestStart < safeHistory.size()) {
      prompt.append(HISTORY_HEADING);
      for (int i = newestStart; i < safeHistory.size(); i++) {
        Message message = safeHistory.get(i);
        prompt.append(message.role.label).append(": ").append(message.body).append('\n');
      }
    }
    if (!referenceSection.isEmpty()) {
      prompt.append(referenceSection);
    }
    return prompt.append("User: ").append(question).append(ANSWER_INSTRUCTION).toString();
  }

  private static String buildReferenceSection(Reference reference, String question) {
    if (reference == null || reference.text.isEmpty()) {
      return "";
    }
    int fixedContentLength =
        SYSTEM_INSTRUCTIONS.length()
            + "User: ".length()
            + question.length()
            + ANSWER_INSTRUCTION.length()
            + SUMMARY_HEADING.length()
            + HISTORY_HEADING.length()
            + REFERENCE_HEADING.length()
            + 1;
    int availableExcerptChars = Math.max(0, MAX_PROMPT_CHARS - fixedContentLength);
    int excerptLength =
        Math.min(reference.text.length(), Math.min(MAX_REFERENCE_CHARS, availableExcerptChars));
    if (excerptLength == 0) {
      return "";
    }
    String excerpt = reference.text.substring(0, excerptLength);
    return REFERENCE_HEADING + excerpt + '\n';
  }

  private static int calculateHistoryBudget(String question, String referenceSection) {
    int fixedContentLength =
        SYSTEM_INSTRUCTIONS.length()
            + referenceSection.length()
            + question.length()
            + "User: ".length()
            + ANSWER_INSTRUCTION.length()
            + SUMMARY_HEADING.length()
            + HISTORY_HEADING.length();
    return Math.max(0, MAX_PROMPT_CHARS - fixedContentLength);
  }

  private static int findNewestStart(List<Message> history, int historyBudget) {
    int newestStart = history.size();
    int usedChars = 0;
    for (int i = history.size() - 1; i >= 0; i--) {
      Message message = history.get(i);
      int messageLength = message.role.label.length() + 2 + message.body.length() + 1;
      if (usedChars + messageLength > historyBudget) {
        break;
      }
      usedChars += messageLength;
      newestStart = i;
    }
    return newestStart;
  }

  private static int totalLength(List<Message> messages) {
    int total = 0;
    for (Message message : messages) {
      total += message.role.label.length() + 2 + message.body.length() + 1;
    }
    return total;
  }

  private static String summarize(List<Message> history, int endExclusive, int maxChars) {
    StringBuilder summary = new StringBuilder();
    int start = Math.max(0, endExclusive - MAX_SUMMARY_MESSAGES);
    for (int i = start; i < endExclusive; i++) {
      int remainingChars = maxChars - summary.length();
      if (remainingChars <= 0) {
        break;
      }

      Message message = history.get(i);
      String body = message.body.replace('\n', ' ').trim();
      String prefix = (summary.length() == 0 ? "" : " | ") + message.role.label + ": ";
      int availableBodyChars = remainingChars - prefix.length();
      if (availableBodyChars <= 0) {
        break;
      }
      if (body.length() > availableBodyChars) {
        body = body.substring(0, availableBodyChars);
      }
      if (!body.isEmpty()) {
        summary.append(prefix).append(body);
      }
    }
    return summary.toString();
  }

  static String buildFromStoredMessages(
      String question, List<Message> storedMessages, Reference reference) {
    List<Message> safeMessages = storedMessages == null ? Collections.emptyList() : storedMessages;
    int currentQuestionIndex = findCurrentQuestionIndex(question, safeMessages);
    List<Message> history = safeMessages.subList(0, currentQuestionIndex);
    return build(question, history, reference);
  }

  private static int findCurrentQuestionIndex(String question, List<Message> messages) {
    for (int i = messages.size() - 1; i >= 0; i--) {
      Message message = messages.get(i);
      if (message.role == Role.USER && message.body.equals(question)) {
        return i;
      }
    }
    return messages.size();
  }

  enum Role {
    USER("User"),
    ARK("ARK");

    private final String label;

    Role(String label) {
      this.label = label;
    }
  }

  static final class Message {
    final Role role;
    final String body;

    Message(Role role, String body) {
      if (role == null) {
        throw new IllegalArgumentException("Message role must not be null.");
      }
      this.role = role;
      this.body = body == null ? "" : body;
    }
  }

  static final class Reference {
    final String text;

    Reference(String text) {
      this.text = text == null ? "" : text;
    }
  }
}
