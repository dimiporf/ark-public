<p align="center">
  <img src="docs/images/ark-app-icon.png" width="100" alt="ARK Android app icon">
</p>

<h1 align="center">ARK</h1>
<p align="center"><strong>Offline knowledge. In your pocket.</strong></p>
<p align="center">Archived Resources and Knowledge</p>

**ARK is an offline survival chat for civilians facing power cuts, supply shortages, and network outages.** Once the model and references are on your phone, you can ask questions in plain English, follow up when the situation changes, and see the saved source behind an answer.

<p align="center">
  <a href="#three-questions-when-the-network-goes-down">See the conversations</a> ·
  <a href="#install-on-android">Install on Android</a> ·
  <a href="#how-the-chat-works">How it works</a> ·
  <a href="#library">Browse the Library</a>
</p>

<table align="center">
  <tr>
    <td align="center"><img src="docs/images/ark-launch.jpg" width="216" alt="ARK Android launch screen with its emblem on a cream background"></td>
    <td align="center"><img src="docs/images/ark-startup.jpg" width="216" alt="ARK startup screen with landscape artwork and the offline model preparation status"></td>
  </tr>
  <tr>
    <td align="center">Android launch screen</td>
    <td align="center">Preparing the offline model</td>
  </tr>
</table>

## Three questions when the network goes down

The power cuts out and the phone loses service. The tap runs dry, your brother cuts his leg, and you have food on the counter with no working cooker. Here is what those moments look like in ARK.

The scenes are fictional illustrations. The conversations are actual Android development captures made offline. They use demo references, including some still being developed for installable packs.

### 01 · No running water

**“Where can I find safe drinking water in an emergency?”**

<table>
  <tr>
    <td width="45%"><img src="docs/images/ark-scene-water.jpg" width="380" alt="An empty glass under a dry tap"></td>
    <td width="55%"><img src="docs/images/ark-chat-water.jpg" width="380" alt="The real ARK chat shows the drinking-water question, its answer, the source, and the composer"></td>
  </tr>
</table>

The chat shows the water safety reference it used. If your supplies change, you can keep going in the same conversation. [See the follow-up about a portable filter](docs/images/ark-chat-water-followup.jpg).

### 02 · A cut that may need care

**“Should I seek medical advice for a deep or dirty wound?”**

<table>
  <tr>
    <td width="45%"><img src="docs/images/ark-scene-first-aid.jpg" width="380" alt="An injured sibling sitting indoors during a blackout, holding a cloth against a minor cut"></td>
    <td width="55%"><img src="docs/images/ark-chat-first-aid.jpg" width="380" alt="The real ARK wound-care follow-up with a source and the visible First Aid demo notice"></td>
  </tr>
</table>

The conversation starts with a small cut during cleanup. The follow-up asks when it needs professional care. The capture keeps the First Aid demo notice visible.

### 03 · Food, water, and no stove

**“I have food and drinking water but no stove or matches. What can I do?”**

<table>
  <tr>
    <td width="45%"><img src="docs/images/ark-scene-cooking.jpg" width="380" alt="Rice and drinking water next to an electric cooker during a power outage"></td>
    <td width="55%"><img src="docs/images/ark-chat-cooking.jpg" width="380" alt="The real ARK chat about food without a stove, followed by a question about a safe outdoor cooking site"></td>
  </tr>
</table>

The first answer works with what you have. If you later find a lighter and dry wood, you can ask where you could safely cook. That next question points to a different reference in the same chat.

## How the chat works

- **Ask a follow-up in your own words.** ARK carries recent conversation details forward. A new constraint such as having a filter but no heat can change which reference it chooses.
- **See where the answer came from.** If ARK uses a local passage, the source row shows the reference behind the answer. Open it for more detail.
- **Use it without a connection.** After setup, generation runs on the Android phone. Installed packs supply references from local storage. The debug build also has a small set of bundled references for demonstrations.
- **Handle gaps explicitly.** Supported emergency topics pass through an answer check. It can return the saved reference when generated text fails its checks. For an emergency question without matching evidence, the app can report that it could not find suitable offline guidance.

### From a question to a local reference

The Flutter chat passes the current question and relevant conversation details to the emergency router. This excerpt is from [the chat flow](lib/main.dart).

```dart
final firstAidRoute = await _firstAidLibrary.resolve(
  question,
  followsFirstAid: emergencyContext != null,
  context: emergencyContext,
);
```

The [prompt builder](lib/models/conversation_prompt.dart) combines the question, a bounded amount of history, and any retrieved evidence. If generation is rejected for context length, the [retry path](lib/models/context_aware_generation.dart) can use less history. Supported emergency answers then pass through [EmergencyAnswerGuard](lib/models/emergency_answer_guard.dart).

```dart
final guardedAnswer = const EmergencyAnswerGuard().review(
  generatedAnswer,
  firstAidHit,
  question: question,
);
```

This is **retrieval-augmented generation (RAG)**. ARK looks up a saved passage before answering, then uses that evidence to guide what it says. The prototype uses curated topic phrases and weighted text matching. See [RAG architecture](docs/RAG-ARCHITECTURE.md) for the retrieval and package rules, [local inference](engine/README.md) for model setup, and [implementation and release criteria](IMPLEMENTATION.md) for the development plan.

## Recent conversations

<img src="docs/images/ark-recent.jpg" width="480" alt="The Recent sheet in ARK showing a saved First Aid conversation with four messages">

Open **Recent**, then tap a saved conversation to read it again or continue it. Start a new chat with **+**. Conversations are stored locally on the device.

## Library

<img src="docs/images/ark-library.jpg" width="360" alt="Android Library screen showing all ten ARK categories with Soon labels in the captured build">

| | |
| --- | --- |
| Mathematics | First Aid |
| Water & sanitation | Food & cooking |
| Food growing | Shelter |
| Fire & energy | Tools & repairs |
| Navigation | Communications |

**Soon** means there is no package available to install for the category in this build. **Available** means an eligible package is in the catalog. **Installed** means the device has a local copy for retrieval.

Packages will be made available in stages as the content is developed, reviewed and tested. In the screenshot all ten tiles show **Soon**. Bundled debug references let the team demonstrate retrieval while installable packages are still being prepared.

## Install on Android

Use Flutter with Dart **3.13.2 or newer in the 3.x series**, an Android SDK and platform tools, and a compatible JDK. Enable USB debugging and confirm the phone is listed by `adb devices`.

```sh
git clone https://github.com/dimiporf/ark-public.git
cd ark-public
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

1. Open **ARK** from the Android launcher.
2. Follow the [model download, checksum and device setup instructions](engine/README.md#local-model-setup). The model is a separate download of roughly **547 MB** and is required for local generation.
3. Turn off connectivity and try asking a question and a follow-up. Debug reference answers can be exercised separately from model generation.

The app entry point is [lib/main.dart](lib/main.dart), with the Android host in [android/](android/). For device checks, see the [Android test plan](delivery/s26-ultra/FLUTTER-PORT-TEST-PLAN.md).

## Demo status

ARK is a **work in progress**. The app can miss a topic, pick an incomplete reference, or give incorrect advice. First Aid demo content has **not been clinically reviewed**. Follow local authorities and qualified professionals for urgent or safety-critical decisions. The screenshots show what has been demonstrated on a development device. Installable package availability and answer quality remain part of the development work.

## License

The original ARK software is available under [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for scope and upstream attribution. The [Qwen model](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct) is downloaded separately.
