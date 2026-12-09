# ARK UI and device smoke tests — 2026-12-08

Device: Samsung Galaxy S26 Ultra (`SM-S948B`), Android app id `org.ark.mvp`.

## UI changes

- Setup shows whether the local model is present and whether Mathematics is installed for offline use.
- Chat shows offline/device status, current work step with spinner, elapsed answer time, and an actual source badge/button after a reference hit.
- Message cards and composer have clearer contrast and spacing; setup warns that prototype answers may be incomplete or wrong.

## Results

1. `What is two plus two` → **Pass**. Local answer: “Two plus two is four.”
2. `What’s 15 percent of 80 kg?` → **Pass**. Local answer: “15% of 80 kg is 12 kg.” UI showed source “Calculating a percentage” and the completion status.
3. `How do bridges support heavy cars` → **Execution pass, quality concern**. The model answered locally without a pack citation, but the explanation about load distribution was oversimplified/inaccurate. Do not treat general knowledge as validated.
4. More than 1,400 input characters → **Not verified**. ADB keyboard injection did not reliably place the long string in the field, so the guard was not exercised end to end.

No app crash was observed during the short-prompt smoke tests. Peak observed process PSS was about 0.82 GB. These checks do not certify answer quality or other phones.

## UI regression checks

Device: Samsung Galaxy S26 Ultra (`SM-S948B`, Android 16). The library is a 2-column × 5-row icon grid. It occupies the available screen area; no “Your library” heading or offline explanation is shown on that screen. Only Mathematics has an installed content pack; the other nine categories are visual placeholders for later content.

1. **Small portrait — 720×1600 at 320 dpi:** Pass. All ten category labels, their statuses and “Open chat” were visible in the same viewport. Screenshot: `ui-tests/library-grid-portrait-720x1600-final.png`.
2. **Landscape — 3120×1440 at 560 dpi:** Pass. All ten tiles and “Open chat” fit without scrolling. Screenshot: `ui-tests/library-grid-landscape-final.png`.
3. **Theme follows device:** Pass. Light and dark system modes were checked; colors and status/navigation icon contrast adapt automatically, without an in-app theme switch. Screenshots: `ui-tests/library-grid-light-final.png`, `ui-tests/library-grid-dark-final.png`.
4. **Pack toggle:** Pass. Mathematics switched Installed → Add → Installed and its local package file remained available.
5. **Responsive portrait baseline:** Pass at 1080×2340; all ten categories and “Open chat” remained visible. Screenshot: `ui-tests/library-grid-light-final.png`.

The tested UI build was assembled successfully and installed on the device. System night mode and display size/density overrides were restored after testing. These are visual/device smoke checks on one phone, not a guarantee for every Android device.

## Chat question and answer presentation review

- Fixed dark mode contrast: user question bubbles now use a dark surface with light text. Light mode retains a pale mint surface with dark text.
- Removed the idle status panel. It appears only during local processing and keeps the existing stage/progress message and on-device privacy note.
- Answers now clearly distinguish `LIBRARY SOURCE · <title>` from `GENERAL ANSWER · NO LIBRARY SOURCE`; referenced answers expose a `Read reference` action.
- Updated the answer prompt to make follow-ups such as “more details” add new explanatory details/examples instead of paraphrasing the previous answer. This prompt behavior was not verified with a new model generation in this UI review.
- Verified on the existing Sun conversation in light and dark mode and inspected the layout in landscape. The prior duplicated Sun response is already stored conversation history, so it remains visible; new turns use the updated prompt.
- Updated debug APK: `ARK-debug.apk`.

## Recent and answer metadata refinement

- Removed the general-answer/no-source label and generation duration from rendered answer cards. Actual references remain available through the `Read reference` action.
- Replaced the platform generic selection list with an ARK-styled Recent dialog: themed panel, new-conversation action, tappable conversation cards and latest user-message preview.
- Checks passed: debug build/install; light and dark Recent panel screenshots; landscape panel layout; New conversation opens an empty chat; selecting the saved Sun conversation returns to that chat; answer UI hierarchy contains neither `GENERAL ANSWER`, `NO LIBRARY SOURCE` nor `on device` labels.
- Screenshots: `ui-tests/recent-panel-light-final.png`, `ui-tests/recent-panel-dark-final.png`, `ui-tests/recent-panel-landscape.png`, `ui-tests/chat-clean-dark-final.png`.
