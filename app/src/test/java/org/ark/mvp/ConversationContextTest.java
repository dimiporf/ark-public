package org.ark.mvp;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.List;
import org.junit.Test;

public final class ConversationContextTest {
  @Test
  public void firstQuestionAppearsOnceWithoutInventedHistory() {
    String question = "What is a safe source of water?";
    String prompt = buildFromStoredMessages(question, messages(user(question)), null);

    assertEquals(1, count(prompt, "User: " + question));
    assertFalse(prompt.contains("Earlier conversation summary"));
    assertFalse(prompt.contains("Recent conversation:"));
  }

  @Test
  public void followUpIncludesThePreviousQuestionAndActualAnswer() {
    String previousQuestion = "I found a stream.";
    String previousAnswer = "Clear water may still contain pathogens; treat it before drinking.";
    String currentQuestion = "I have no filter. What now?";
    List<ConversationPromptBuilder.Message> conversation =
        messages(user(previousQuestion), ark(previousAnswer), user(currentQuestion));

    String prompt = buildFromStoredMessages(currentQuestion, conversation, null);

    assertTrue(prompt.contains("User: " + previousQuestion));
    assertTrue(prompt.contains("ARK: " + previousAnswer));
    assertEquals(1, count(prompt, "User: " + currentQuestion));
    assertTrue(prompt.indexOf(previousQuestion) < prompt.indexOf(previousAnswer));
  }

  @Test
  public void repeatedQuestionUsesTheLatestMatchingTurnAsTheCurrentQuestion() {
    String repeatedQuestion = "Can I drink the water?";
    List<ConversationPromptBuilder.Message> conversation =
        messages(
            user(repeatedQuestion),
            ark("Treat it first because clear water may still contain pathogens."),
            user(repeatedQuestion));

    String prompt = buildFromStoredMessages(repeatedQuestion, conversation, null);

    assertTrue(
        prompt.contains("ARK: Treat it first because clear water may still contain pathogens."));
    assertEquals(2, count(prompt, "User: " + repeatedQuestion));
  }

  @Test
  public void longHistoryIsCompactedAndThePromptStaysWithinItsCharacterBudget() {
    List<ConversationPromptBuilder.Message> conversation = new ArrayList<>();
    for (int i = 0; i < 12; i++) {
      conversation.add(user("Earlier question " + i + " details " + repeat('u', 180)));
      conversation.add(ark("Earlier answer " + i + " useful fact " + repeat('a', 240)));
    }
    conversation.add(user("Please continue using the last answer."));

    String prompt =
        buildFromStoredMessages("Please continue using the last answer.", conversation, null);

    assertTrue(prompt.contains("Earlier conversation summary (compressed"));
    assertTrue(prompt.contains("Recent conversation:"));
    assertTrue(prompt.contains("Earlier answer 11 useful fact"));
    assertFalse(prompt.contains("Earlier question 0 details"));
    assertTrue(prompt.length() <= 2_400);
  }

  @Test
  public void longQuestionAndReferenceDoNotPushPromptPastBudget() {
    String question = repeat('q', 1_400);
    String sourceText = repeat('s', 2_000);
    List<ConversationPromptBuilder.Message> conversation =
        messages(user("Earlier question"), ark("Earlier answer"), user(question));

    String prompt =
        buildFromStoredMessages(
            question, conversation, new ConversationPromptBuilder.Reference(sourceText));

    assertTrue(prompt.contains("User: " + question));
    assertTrue(prompt.contains("Library reference (retrieved for this question):"));
    assertTrue(prompt.length() <= 2_400);
  }

  @Test
  public void retrievedEvidenceIsLabeledAndSeparateFromTranscript() {
    String question = "Can I drink it now?";
    String evidence = "CDC reference: boil water when applicable.";
    List<ConversationPromptBuilder.Message> conversation =
        messages(user("I found a stream."), ark("Treat it first."), user(question));

    String prompt =
        buildFromStoredMessages(
            question, conversation, new ConversationPromptBuilder.Reference(evidence));

    assertTrue(prompt.contains("Library reference (retrieved for this question): " + evidence));
    assertTrue(
        prompt.indexOf("Recent conversation:")
            < prompt.indexOf("Library reference (retrieved for this question):"));
  }

  private static String buildFromStoredMessages(
      String question,
      List<ConversationPromptBuilder.Message> conversation,
      ConversationPromptBuilder.Reference reference) {
    return ConversationPromptBuilder.buildFromStoredMessages(question, conversation, reference);
  }

  private static ConversationPromptBuilder.Message user(String body) {
    return new ConversationPromptBuilder.Message(ConversationPromptBuilder.Role.USER, body);
  }

  private static ConversationPromptBuilder.Message ark(String body) {
    return new ConversationPromptBuilder.Message(ConversationPromptBuilder.Role.ARK, body);
  }

  private static List<ConversationPromptBuilder.Message> messages(
      ConversationPromptBuilder.Message... messages) {
    List<ConversationPromptBuilder.Message> result = new ArrayList<>();
    for (ConversationPromptBuilder.Message message : messages) {
      result.add(message);
    }
    return result;
  }

  private static int count(String text, String value) {
    int result = 0;
    int offset = 0;
    while ((offset = text.indexOf(value, offset)) >= 0) {
      result++;
      offset += value.length();
    }
    return result;
  }

  private static String repeat(char character, int count) {
    StringBuilder result = new StringBuilder(count);
    for (int i = 0; i < count; i++) {
      result.append(character);
    }
    return result.toString();
  }
}
