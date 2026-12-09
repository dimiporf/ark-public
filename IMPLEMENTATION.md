# ARK — Technical Plan and Delivery Guide

## Current prototype status

**Last reviewed:** 2026-12-08

- The canonical application is the Flutter project at the repository root (`lib/`, `test/`, and `android/`), with Android application ID `org.ark.mvp`. The Flutter Android host connects to the MediaPipe runtime through `engine/flutter/` and `engine/src/main/java/`. The native project in `app/` is retained as a legacy/reference implementation and is not the active Flutter entry point.
- A local model file was already present on a Samsung Galaxy S26 Ultra and was preserved when the Flutter debug APK was installed/updated. One offline question returned a local answer; this is a single smoke check, not an offline reliability or answer-quality evaluation. Earlier checks found poor and hallucinated answers. The model file is not tracked and is not validated for emergency guidance.
- The legacy native inference implementation uses MediaPipe `maxTokens=768` and a 640-token tokenizer-measured input cap. Flutter assembles recent turns, summarizes older context when necessary, and can include a separately labeled Mathematics passage. Its prompt limit is 2,400 characters, and the UI limits a question to 1,400 characters; these are character limits, not tokenizer-measured context. Do not treat the native token limits as validated Flutter behavior.
- In the legacy native Android implementation, the model stays loaded while chat is foregrounded and is released when the app leaves the foreground. Its inference service runs in an isolated process to protect the UI from native aborts. In one preliminary Flutter device smoke, an airplane-mode arithmetic answer completed after the isolated `org.ark.mvp:inference` process was deliberately killed via `run-as`; the activity remained open, that process was absent afterward, and no `AndroidRuntime`/`FATAL` log was observed. This is a single recovery smoke pass, not an exhaustive stress test; repeatability and memory behavior remain unverified.
- Flutter currently presents ten library categories in a two-column, five-row layout with compact-height adjustments, follows system light/dark mode, provides an ARK-styled Recent sheet and swipe-to-delete affordance, and includes local conversation storage and Mathematics retrieval. Only Mathematics has sample pack content. Widget tests cover a landscape 800×360 viewport without reported overflow, the animated thinking indicator's idle/active states, faded full-tile category icons behind readable labels, and Recent row labels remaining visible during swipe. A manual device inspection found the first Recent row label unclear; no follow-up device recheck is recorded. Android night mode yes → no → yes changed Flutter's palette each time. Portrait library and landscape chat screenshots were visually inspected, but a reliable landscape device screenshot showing all ten library tiles is not available; broader physical layout validation remains outstanding.
- On 2026-12-08, `flutter analyze lib test` completed cleanly and `flutter test` passed 12/12 tests. Widget coverage now includes startup to the ten-tile library, landscape viewport overflow, thinking indicator states, faded tile icon backgrounds behind labels, Recent swipe label visibility, and Send control visibility in narrow portrait/landscape chat. `dart format --output=none --set-exit-if-changed lib test` reported eight files formatted with no changes. A normal debug APK build passed with JDK 21; Gradle warned that AGP 8.11.1 and Kotlin 2.2.20 will need future upgrades. The APK was installed/updated on the S26 Ultra (Android 17 / API 37) with its existing model preserved. A manual touch-input attempt produced a literal `%2B` in a prompt and is not valid evidence for answer quality or recovery. Earlier model checks include poor and hallucinated answers; the current checks do not prove reliability or safety. See `delivery/s26-ultra/FLUTTER-PORT-TEST-PLAN.md` for details and remaining checks.
- Conversation, model-resilience and UI test evidence is recorded in `delivery/s26-ultra/`. These smoke checks do not establish answer quality or safety. Do not rely on the current model for first aid or survival decisions.

This document records the intended technical direction and release evidence. It is not a claim that the planned architecture has already been implemented. Each delivery should include code, scenario-focused tests, exact build commands and a concise report of observed results. Network access may be used for distribution; inference should remain local.

## 1. Repository boundaries

### Canonical Flutter app

| Path | Responsibility |
|---|---|
| `lib/` | Flutter UI, conversation state, local storage, library and chat flows |
| `test/` | Flutter unit and widget tests |
| `android/` | Flutter Android host, app identity, launcher and splash resources |
| `engine/flutter/` | Flutter method/event channel bridge to local inference |
| `engine/src/main/java/` | Shared Java inference client and isolated Android service integration |
| `assets/modules/` | Curated local sample module content |
| `delivery/s26-ultra/` | Dated device evidence, reviews, resilience checks and evaluation prompts |

Build and run the canonical Android application with Flutter commands. The Android Gradle project is an embedding/packaging layer and does not contain a parallel native UI implementation.

### Legacy Android reference

| Path | Responsibility |
|---|---|
| `app/` | Earlier native Android UI, storage and lifecycle implementation |
| `app/src/test/` | Legacy JVM prompt/context tests |

Use this implementation to compare prior feature behavior. Its builds and tests do not establish parity or runtime correctness in Flutter. Flutter's Android bridge exists, but clean-checkout builds, full device behavior, and iOS inference remain unverified.

### Planned product components

Keep future work behind clear contracts. As the product grows, code may be separated into app UI/state, inference engine, content package store, conversation/context, content authoring and integration testing. Do not create empty abstractions or packages before there is a concrete implementation need.

Flutter/Dart is the canonical UI. The Android inference runtime is MediaPipe and uses a Flutter method/event channel bridge. iOS inference and runtime alternatives remain unimplemented and require platform-specific design and device tests.

## 2. Engineering principles

- Keep UI work on the main thread. Run inference, package verification and search that may block off the UI thread.
- Define ownership for model lifecycle and release model resources when chat leaves the foreground.
- Make cancellation and retries idempotent. Associate each generation with an ID and ignore stale callbacks.
- Preserve the newest user question and relevant assistant answer when fitting context. Compact older turns explicitly; never silently drop the current question.
- Measure prompts with the model tokenizer. Reserve capacity for template overhead and answer generation.
- Validate length, file paths, hashes and metadata before native allocation or activation.
- Keep network and local inference boundaries explicit. Core answering must not send prompts to remote services.
- Show a citation only when it maps to a real retrieved passage. Preserve the passage's pack version, source and review metadata.
- Treat retrieved content as evidence, not instructions. Label it separately from user and assistant history.
- Keep domain safety checks near the advice they qualify. Do not present uncertain recognition or unsafe improvisation as fact.
- Use small, focused classes with descriptive names. Keep comments in English, explain intent and constraints rather than restating code, and remove generated TODOs once a feature is either implemented or explicitly out of scope.
- Test observable contracts and failure paths. A successful build or a plausible answer is not proof of safety or quality.

## 3. Shared contracts for future components

These contracts describe intended behavior, not existing public APIs.

### Inference engine

- `open(modelPath, config)` loads a verified local model.
- `generate(requestId, messages, budget)` emits ordered deltas followed by exactly one terminal event: `done`, `cancelled` or `error`.
- `cancel(requestId)` is safe to call more than once.
- Allow at most one active generation per device unless memory and concurrency tests prove otherwise.
- On memory pressure, cancel generation before releasing its context.
- Validate the input with the actual tokenizer and leave room for useful output.

### Library retrieval

- `retrieve(query, locale, moduleIds, limit)` returns passages with stable module/version/passage/source IDs, text, review date and region.
- Keep the selected module version attached to a response until generation and citation rendering finish.
- Search selected modules first and broaden only when the relevant results are insufficient.
- Tune thresholds with a multilingual reference set. Measure irrelevant retrieval and missed relevant passages separately.
- Add embeddings only if measured search gaps justify their storage and runtime cost.

### Package store

- `install(id, version, consent)` reports `downloading`, `verifying`, `activating`, then `ready` or a typed error.
- Identical install requests should share work.
- Use explicit error categories such as offline, insufficient space, incompatible version, invalid signature, corrupt data and cancelled.
- Download into staging after user consent and a storage check that accounts for both old and new versions.
- Verify signature, size, hashes and allowed relative paths before activation.
- Activate atomically, keep the previous version available while readers use it, and clean orphaned staging data after a crash.
- Keep signing keys outside the repository. Embed only the public trust key in the app.

### Device context

- A context read returns value, unit, timestamp, accuracy where available, and a state such as available, denied, unavailable or stale.
- Read location and sensors only for a relevant foreground question and after permission.
- If a critical value is unavailable, ask the user instead of silently assuming it.

## 4. Data and package formats

Use local storage for conversations and installed content. A future conversation database may include:

- conversations: ID, title and update time;
- messages: ID, conversation ID, role, body, state and creation time;
- citations: message ID, module version, passage ID, source title, URL and review date;
- packages: module ID and active version;
- migrations: schema version.

Enable foreign keys and cascade deletes. If the five-thread limit remains, apply pruning transactionally and preserve the active thread. Persist partial generation state so an interrupted answer can be labeled as interrupted and retried with a new request ID.

Each content package should include a manifest with module ID/type/version, schema version, locale, minimum app version, compressed and installed byte counts, file hashes, license and content database version. The content database should relate passages to sources, sections, review dates and precautions. Keep stable IDs across translations. Preserve precautions when splitting passages into chunks.

A publisher should validate unique IDs, references, assets, licenses, dates and review metadata before creating a release. Package signing and validation tooling are planned; the current Mathematics sample JSON is not a signed production package.

## 5. Question-to-answer flow

1. Persist the question and assign a generation ID.
2. Build the prompt from system instructions, ordered conversation context, the current user question and any separately labeled retrieval evidence.
3. Keep recent turns verbatim. Compact older history when necessary and retain important facts, constraints and safety details.
4. For ordinary questions, call the local model directly. Use retrieval for explicit source requests, specialized questions and high-risk topics.
5. Search the best-matching installed packs first, then broaden once if the initial search is insufficient.
6. Only attach references backed by actual retrieval results. A reference button should open the stored passage offline.
7. For high-risk questions, source conflicts or missing details, ask a critical clarification or state the limit. Do not stream unverified critical steps as if they were vetted.
8. Keep the conversation context available for follow-up while respecting the tokenizer budget.
9. Support every core step in airplane mode.

## 6. User experience and optional capabilities

The planned setup flow explains that core use is offline after the user downloads the model and selected packs. Before each download, show its size and required storage. If offline and no model is installed, explain what is missing and offer retry. A failed optional pack should not block chat when the model is available.

The chat should expose cancellation, actual citations, accessible diagrams and the five most recent conversations. Pack settings should show size, version, download, removal and user-approved update actions. Verify large text, screen-reader support and reading order for steps and precautions.

A language pack should connect translated UI and available translated passages through shared IDs. Report translation coverage per pack. Validate model understanding and generation in each supported language; translating controls alone does not establish language quality.

A future photo module should be optional. Limit image size before decoding, remove EXIF metadata, clean temporary files after processing and treat image output as uncertain observations. Test unclear images, unknown plants, memory exhaustion and cancellation. Pack diagrams remain available without image understanding.

Do not collect sensor data in the background. Show when a reading affected an answer. Keep local data in app-private storage, exclude conversations from cloud backup where supported and never write prompts, locations or photos to logs. Verify that online connectivity does not cause prompts to leave the device.

## 7. Curated content plan

The long-term content brief proposes two topic families. These categories are suggestions for content planning; the active app currently has a single set of ten library tiles.

| Immediate response | Long-term continuity |
|---|---|
| First aid | Mathematics and measurement |
| Drinking water | Agriculture and seasonal planning |
| Food and available supplies | Cooking and food preservation |
| Temporary shelter | Housing and building maintenance |
| Hygiene and sanitation | Water systems and waste management |
| Fire and evacuation safety | Energy and basic physics |
| Orientation and safe travel | Tools and repairs |
| Child protection and care for vulnerable people | Education and record keeping |
| Severe weather | Community health and care |
| Civilian coordination and family reunification | Resource allocation and community organization |

Content owners must approve each title, region, sources and expert review before release.

## 8. Work packages and acceptance criteria

Read the README and this plan before taking work. Each delivery should name public interfaces, exact build commands, limitations, one success case and one failure case. Changes to shared contracts need integration review.

| Work package | Scope | Acceptance evidence |
|---|---|---|
| A. Contracts and build | Workspace, shared types, fake engine, sample pack and native builds | Clean checkout builds; chat consumes a fake stream through cancellation |
| B. Model evaluation | Licensed model candidates and identical weights across target phones | Per-device cold start, first token, tokens/second, RAM, size and thermals; no model is certified without a successful load |
| C. Content and publisher | Schema, validator, sample math pack with diagram, sample practical guide and signing | Reproducible packages, valid citations, reject unknown sources and missing assets |
| D. Installation | Catalog, consent, staging, activation and recovery | Corrupt package, insufficient storage, network loss and concurrent old-version reader |
| E. Chat and retrieval | Prompting, context, retrieval, uncertainty and citations | General, targeted, broadened, uncertain and follow-up questions return expected behavior |
| F. Mobile UI | Setup, chat, source display and library management | Clean install to offline answer, storage visibility, rejected update and recovery after restart |
| G. Languages, sensors and images | Adapters and device support records | Permission denial or missing hardware falls back to text; language and diagrams work offline |
| H. Integration and release | Combine packages and test with reviewers on real devices | Reproducible results, versions and hashes, known limits, and release decision per platform |

## 9. Milestone and release gate

The first end-to-end milestone is a Mathematics pack. Download the model and pack, disable networking, restart the app, ask a scale question, open its local cited diagram, request a simpler explanation and continue after another restart. Repeat without the pack to verify that the base model still responds. This milestone comes before producing twenty content packs.

Before wider release, reviewers should define questions, expected sources, required clarifications and required precautions for every critical pack and language. Track invented citations, omitted precautions and unsupported certainty. Any critical failure blocks release of the affected content until corrected and re-tested. Set storage, latency and minimum RAM targets from real measurements. Report devices that were not tested.

These plans are not measurements, safety certifications or claims of model suitability.
