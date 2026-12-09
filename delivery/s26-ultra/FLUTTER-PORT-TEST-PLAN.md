# Flutter Port Test Plan and Parity Matrix

## Checks run

The Flutter SDK is available at `C:\src\flutter` (revision `d3b14c87690`). Run commands from the repository root:

```powershell
& 'C:\src\flutter\bin\flutter.bat' test
& 'C:\src\flutter\bin\flutter.bat' analyze
& 'C:\src\flutter\bin\flutter.bat' devices
& 'C:\src\flutter\bin\flutter.bat' build apk --debug
```

Latest checks on 2026-12-08: `flutter analyze lib test` completed cleanly and `flutter test` passed 12/12 tests. Coverage includes conversation JSON compatibility, malformed-message tolerance, bounded prompt context and long-input handling, Mathematics module install/retrieve/remove, startup into the 10-tile grid, landscape viewport overflow, thinking indicator idle/active states and glow, faded tile icon backgrounds with readable labels, Recent swipe label visibility, and Send control visibility in narrow portrait/landscape chat. `dart format --output=none --set-exit-if-changed lib test` reported eight files formatted with no changes. The connected device inventory included a Samsung Galaxy S26 Ultra (`SM-S948B`, Android 17 / API 37), Windows, Chrome, and Edge.

A Flutter debug APK was built with JDK 21 using `flutter build apk --debug`, installed/updated on the S26 Ultra, and retained the already-installed local model file. An earlier build used `--android-skip-build-dependency-validation`; a later normal debug build passed without that option. Gradle warned that AGP 8.11.1 and Kotlin 2.2.20 will need future upgrades. One offline question returned a local answer; no crash log was observed during that short check. After pressing Home and checking the process list, the inference process PID was no longer present, consistent with the background release hook. A manual touch-input attempt also produced a literal `%2B` in one prompt, so that input attempt is invalid evidence for prompt quality or recovery. Earlier model evaluations remain poor and include hallucinated answers; successful local inference is not evidence of answer quality or safety.

## Parity matrix

| Native Android capability | Flutter counterpart | Evidence | Status / remaining validation |
| --- | --- | --- | --- |
| Conversation message and thread persistence with old role compatibility | `ConversationMessage` and `ConversationThread` JSON models | `test/models/conversation_test.dart` | Unit tested for legacy roles, round-trip reference metadata, malformed messages, and retaining valid messages. Device persistence/restart not covered. |
| Local Mathematics library installation and removal | `MathLibrary.install`, `remove`, `isInstalled` | `test/math_library_test.dart` | Unit tested using a temporary support directory. |
| Mathematics passage retrieval | `MathLibrary.retrieve` | `test/math_library_test.dart` | Basic matching, unrelated query, and no installed module covered. Ranking parity against all native examples remains untested. |
| Model setup, loading, inference, and recovery | Flutter engine method channel | Debug APK build/install and one airplane-mode inference while the isolated `org.ark.mvp:inference` process was deliberately killed via `run-as` | Preliminary single recovery smoke pass: the answer completed, the inference process was absent afterward, the activity remained open, and no `AndroidRuntime`/`FATAL` log was observed. This is not exhaustive crash-recovery or stress coverage. |
| Conversation prompt context and bounded history | `ConversationPrompt` in Dart | `test/models/conversation_prompt_test.dart` | Two unit tests pass for preserving recent turns, compacting old context, and respecting the configured input character limit. Follow-up/repeated-question parity and actual model tokenization remain untested. |
| ARK library home, responsive 2×5 grid, icons and splash branding | Flutter UI | `test/widget_test.dart`; portrait library and landscape chat screenshot inspection | Widget tests pass for startup to the 10-tile grid, readable labels over faded full-tile icons, and resizing that screen to a landscape 800×360 viewport without reported overflow. Send control visibility is also tested in narrow portrait/landscape chat. The physical portrait library and landscape chat were visually inspected, but there is no reliable device screenshot confirming all ten library tiles fit in landscape; broader device layouts remain unverified. |
| Recent conversations UI and swipe-to-delete confirmation | Flutter chat UI | `test/widget_test.dart`; manual S26 Ultra inspection of Recent and swipe affordance | Widget test passes: swipe reveals themed Delete while the title and message count remain visible. Manual device inspection also opened Recent and revealed the delete button, but the first row's label looked missing or unclear. No follow-up device recheck is recorded, so physical label readability remains unverified. Confirmation, cancel, completed deletion, and other rows remain unverified. |
| System light/dark theme behavior | Flutter app theme | Manual Android system night-mode toggle on S26 Ultra | Toggled night mode yes → no → yes; Flutter followed the system setting each time. This is a basic device smoke check, not full theme/accessibility coverage. |
| Thinking indicator and chat composer | `ArkThinkingIndicator` and `ArkChatComposer` | `test/widget_test.dart` | Widget tests pass for idle/active indicator state, its active glow, and Send control visibility in narrow portrait and landscape chat. Real inference-event integration and device behavior across keyboard/IME states remain unverified. |
| Thinking indicator | `ArkThinkingIndicator` in the chat app bar | `test/widget_test.dart` | Widget test passes for idle tooltip/state and active illuminated state. End-to-end synchronization with the real inference event stream is implemented but not covered by an integration test. |
| Background resource release and active-chat model lifecycle | Flutter engine lifecycle bridge | Home/background process check plus one inference-process termination smoke | Process was absent after Home. During the deliberate termination check, the activity remained open and the answer completed. Repeat transitions, memory behavior, and broader recovery/stress testing remain unverified. |
| Offline inference | Local engine bridge | One airplane-mode arithmetic question while isolated inference process was terminated | The answer completed in this single smoke run. This does not establish repeatability, follow-up quality, or answer safety; earlier model checks include poor and hallucinated answers. |

## Latest Android device smoke

Device: Samsung Galaxy S26 Ultra (`SM-S948B`), Android 17 / API 37. The Flutter debug APK was built with JDK 21 and `flutter build apk --debug`, then installed/updated while preserving the existing model file. An earlier build needed `--android-skip-build-dependency-validation`, but a later normal debug build passed; Gradle warned that AGP 8.11.1 and Kotlin 2.2.20 will need future upgrades. In airplane mode, an arithmetic question completed after the isolated `org.ark.mvp:inference` process was deliberately killed via `run-as`; the app activity remained open, the inference process was absent afterward, and no `AndroidRuntime`/`FATAL` log was observed. This is a preliminary single recovery smoke pass, not an exhaustive stress test. A separate Home/background check also found the inference process absent. Android night mode was toggled yes → no → yes and Flutter followed it. Recent opened and swiping left exposed the themed delete button, but the first row's label was missing or unclear in the recorded device inspection. The widget swipe test now verifies labels stay visible, but no follow-up device recheck is recorded, so physical label readability remains unverified. Portrait library and landscape chat screenshots were inspected, but there is no reliable device screenshot confirming all ten library tiles fit. A separate manual touch-input attempt inserted the literal `%2B` into a prompt and is not valid evidence for response quality or recovery. Prior model checks include poor and hallucinated answers; these observations do not establish answer safety.

## Recommended device run

With an Android device attached and the local model available, run:

```powershell
flutter devices
flutter run -d <DEVICE_ID>
```

Then verify setup, chat send/response, follow-up context, Recent selection and deletion, offline operation, background/foreground lifecycle, and process recovery. Record device model, Android version, model asset/version, and observed result for each scenario before marking device parity complete.
