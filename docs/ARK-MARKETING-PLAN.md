# ARK marketing plan

## Positioning

**Lead line:** Practical knowledge when the signal drops.

**Description:** ARK (Archived Resources & Knowledge) is an English-language Android preview for exploring practical questions on a phone. After setup, the model runs on the device. When ARK finds a matching reference, readers can see the source. When it cannot find one for a general answer, it tells the reader to treat the answer as a best guess.

**First audience:** English-speaking Android users who already keep an outage checklist for their household. Start with short power and internet interruptions. Focus the demo on finding water guidance, keeping food safe and asking a follow-up. Make communications planning and remote travel secondary research audiences. Put conflict coverage and health use outside the launch pitch.

**First call to action:** Join the Android preview and try it before an outage.

## Launch assets

| Asset | What to make | Where to use it |
|---|---|---|
| Landing page | Lead line, one phone screenshot, a three-step setup preview, approximate storage requirement for the tested build, and the preview invitation | Link from the repo and invited community posts |
| 30-second screen recording | Show an already configured phone, switch on airplane mode and verify Wi-Fi is off, reopen ARK, ask a supported water question, and open the source | Landing page, GitHub README and preview announcements |
| Two chat screenshots | One answer with a source and one general answer with the best-guess label | Explain confidence in the landing page and onboarding |
| Tester card | Ask for phone model, Android version, setup difficulty, whether an offline answer appeared, and whether the source or best-guess label made sense | Share with the first cohort. Make screenshots optional and ask testers to remove personal details |

### Draft landing page copy

**Practical knowledge when the signal drops.**

Set up ARK before you go offline. Ask a question on your Android phone, follow up in the same chat, and see the source when ARK finds one.

**Join the Android preview**

Early English-language preview. Try it during a planned test, with your usual emergency resources on hand.

## Launch sequence

1. **Validate the demo.** Use the exact build you plan to show. Record two airplane-mode sessions with Wi-Fi off, ideally on different supported Android devices. Show one sourced question and one general question. Log device, build identifier, setup steps, answer mode, and any crashes or misleading answers. Repeat after any change that affects the demo.
2. **Recruit 10–20 people.** Start with people who already prepare for brief outages. Once distribution rights and the installation flow are verified, invite a small group through the project repository and relevant preparedness or Android communities where posting is welcome. Lead with the demo and ask for feedback on setup and source clarity.
3. **Run a one-week preview.** Give participants a single guided exercise. Ask a water or food question, ask a follow-up, and identify whether the answer has a source. Collect feedback with an opt-in form that does not request chat transcripts by default.
4. **Review and iterate.** Fix the top setup and answer-trust failures. Repeat with a fresh group before widening the preview. Prioritize a wider demo only after the core flow is repeatable and model distribution is cleared.

## Pilot scorecard

Targets below guide the pilot. Report actual numerator and denominator with each percentage.

| Measure | Initial target | How to measure |
|---|---:|---|
| Setup completion | 8 of 10 participants who begin setup | Tester confirms the model is ready |
| Offline exercise completion | 8 of 10 participants who finish setup | Tester reopens ARK with Wi-Fi and cellular off and receives an answer |
| Source comprehension | 8 of 10 participants who complete the exercise | Tester identifies which answer had a reference and explains what the best-guess label means |
| Critical issues | Zero unresolved issues before widening | Log crashes, incorrect source routing and unsafe answers separately from general satisfaction |

## Claims to check before publication

- Qualify offline operation with **after setup** and show evidence from the advertised build. Separate local inference, reference access and links that may require internet to open.
- Describe the product as an **Android preview**. Use the actual model size and tested devices from that build. Confirm redistribution rights before offering a model download.
- Show coverage only for the specific examples demonstrated. The ten library categories describe the product structure. Published availability and answer quality require their own evidence.
- Keep claims about first aid limited to the status of the educational content. Use ordinary preparedness examples for acquisition.
- Treat no-account and local-data messaging as release claims to verify against the exact distributed build.
