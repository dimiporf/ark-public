# Retrieval architecture

ARK uses local retrieval to find a reference that can help answer a question before it asks the on-device model to generate text. It uses curated topic phrases and weighted text matching. Installed packages and the references bundled with debug builds provide separate routes to evidence.

## From question to answer

1. **Route by topic.** The app classifies the current question and can use earlier user turns to interpret a short follow-up. The [emergency and First Aid router](../lib/first_aid_library.dart) matches emergency topics and [Mathematics](../lib/math_library.dart) has its own sample retrieval path. Unrelated questions can go to the local model.
2. **Load local evidence.** The [package catalog](../lib/knowledge_package_catalog.dart) reads metadata from the bundled [English catalog](../assets/packages/catalog.en.json) and installs eligible data into app storage. Release eligibility checks cover the package's required topics and the digest of its contents. Small demo references are available through a separate debug path.
3. **Build a bounded prompt.** The [prompt builder](../lib/models/conversation_prompt.dart) combines the current message, recent turns, a compact summary when needed, and a separately labeled reference. Its 2,400-character ceiling is distinct from the inference engine's token limits. The [context retry logic](../lib/models/context_aware_generation.dart) can shorten a request if the runtime rejects its context length.
4. **Generate and check.** The Android [local engine](../engine/src/main/java/org/ark/engine/LocalEngine.java) runs MediaPipe inference on the phone. For supported emergency routes, the [answer guard](../lib/models/emergency_answer_guard.dart) can fall back to reference text when it rejects generated text. An unsupported emergency route receives a limited fallback message. The chat can show the retrieved passage and its source when evidence was used.

## Package scope and status

The catalog is currently bundled with the app. Its [package source interface](../lib/knowledge_package_catalog.dart) provides a boundary for a future remote catalog. The app reads eligible installed packages locally. Dates and status labels in demo builds describe the current catalog state.

Topic matching can miss unusual wording, resolve an ambiguous follow-up to the wrong topic, or retrieve evidence that covers only part of a question. Passing a retrieval or device smoke test does not establish that an answer is safe or clinically reviewed. Package advancement depends on topic coverage, source checks and testing of multi-turn questions.

See the [model setup and limitations](../engine/README.md) and [implementation plan](../IMPLEMENTATION.md).
