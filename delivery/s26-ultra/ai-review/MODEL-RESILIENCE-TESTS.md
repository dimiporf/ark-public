# ARK model resilience and lifecycle

## Runtime behavior

- The model runs in a separate Android process (`org.ark.mvp:inference`). A native MediaPipe abort terminates this worker instead of the chat UI.
- Before inference, the worker tokenizes the full prompt with the model's own tokenizer and rejects prompts that exceed the safe context budget. This avoids relying only on a character-count estimate.
- The main app persists the user turn before inference. A worker disconnect causes one reconnect and retry of the same complete prompt, including recent conversation turns and any retrieved reference. If the UI process itself restarts with a pending turn, it restores the conversation and retries once; after a second interruption, it restores the question in the composer for a deliberate retry.
- While chat is foregrounded, the model is loaded and retained for follow-up questions. The chat shows an indeterminate progress card while loading and while generating.
- When chat leaves the foreground (Home, app switch, or navigation out of chat), the client cancels active work, kills/unbinds the inference process, and frees model memory. Returning to chat reloads the model. The model file remains on device.

## Stress test

Ran five sequential local requests: forest water, the Sun, a follow-up about hydrogen in the Sun, cloud formation, and tree biomass. All five returned; their measured inference times in the clean run were 3.5 s, 2.0 s, 4.2 s, 1.1 s, and 1.7 s (about 14.2 s total). The full responses are in [stress-results.json](stress-results.json).

In a separate run, force-killed the inference process during the third request. Android restarted the worker, the app resubmitted that request, and the runner completed all five requests. The recovered request took about 6 s. The main `org.ark.mvp` process stayed alive, and the AndroidRuntime log showed no UI-process `FATAL EXCEPTION` or `SIGABRT`.

## Lifecycle check

On the Samsung Galaxy S26 Ultra, confirmed that the inference process exists while the chat is open, disappears after pressing Home, and starts again when the app returns. Verified the loading card during the chat warm-up and restored the device's previous Sun conversation after testing.

## Important quality limitation

Crash recovery works; answer reliability is still poor. The stress run invented facts about the Sun and gave incorrect information about tree mass. Process isolation and retries do not make generated content safe or accurate. Survival and medical answers still need vetted offline references, and the model should not be treated as an authority for emergency instructions.

## Build

The final debug APK was rebuilt without the temporary stress/restore activities and installed on the device: [ARK-debug.apk](../ARK-debug.apk).
