# ARK package release plan

```mermaid
flowchart TD
  A[Map the topic and prioritize gaps] --> B[Collect and review authoritative sources]
  B --> C[Build evidence passages and detailed source notes]
  C --> D[Run development questions and follow-up chats]
  D --> E[Freeze package and evaluate on device]
  E --> F{1,000 successful answer turns and review approved?}
  F -- No --> G[Fix corpus, retrieval or response]
  G --> D
  F -- Yes --> H[Publish the reviewed revision as Available]
  H --> I[Install and use offline]
```

## Current evidence

| Area | Evidence | Gap |
| --- | --- | --- |
| First Aid | 41 passages and 41 catalog topics; 40 historical chain turns measured retrieval only | No answer-level human-reviewed turns for the current package revision |
| Device evaluation | First Aid v3 smoke: one 4-turn chain, 4/4 retrieval matches and 4/4 source fallbacks | Smoke checks execution and retrieval only; no answer-quality or clinical review was recorded |
| Emergency Essentials | 30 passages across five categories | Each category needs its own evaluation coverage and approval |
| Mathematics | Three worked references | Development sample |
| Sources | Passage, citation and review metadata | Detailed offline notes still need to be written and reviewed |

## First Aid coverage inventory and release state

First Aid v7 contains 41 passages and declares 41 evaluation topics: 13 existing source-backed passages and 28 proposed passages that remain explicitly marked `unreviewed_demo`. The proposed content is accessible to RAG only in debug/demo builds, and every related answer carries a persistent clinical-review warning. It has not been clinically approved. The stable topic IDs below are the per-topic evaluation units. Cross-cutting dimensions such as age, pregnancy, language, location, severity, and access to emergency services must be sampled within relevant topics rather than counted as separate topic coverage.

| Topic IDs currently required by the catalog | Current coverage |
| --- | --- |
| `scene-safety`, `severe-bleeding`, `adult-child-choking`, `infant-choking`, `burns`, `anaphylaxis`, `poisoning`, `snakebite`, `heat-stroke`, `hypothermia`, `stroke`, `seizure`, `ankle-fracture` | Existing passages; no topic has release-threshold answer review yet |
| `adult-cpr-aed`, `heart-attack`, `asthma-attack`, `shock`, `fainting`, `head-injury`, `chemical-eye-splash`, `nosebleed`, `drowning`, `electrical-injury`, `frostbite`, `hypoglycemia`, `hyperglycemia-dka`, `soft-tissue-injury`, `minor-wound-infection-tetanus`, `dental-injury`, `nonchemical-eye-injury`, `animal-bite`, `insect-bite-sting`, `chemical-skin-exposure`, `internal-bleeding`, `chest-injury`, `abdominal-injury`, `heat-exhaustion`, `dehydration`, `pediatric-fever`, `opioid-overdose`, `unresponsive-breathing` | Draft passages; demo retrieval only, with warning; require 1,000 independent source-and-logic reviewed turns per topic before release |

**Release state: Soon.** The current First Aid revision has 0 held-out answer turns reviewed against the new answer-level protocol and 0/1,000 successful reviewed turns recorded for every topic. The required minimum is 41,000 successful turns across 41 topics. Historical 40/40 chain results measure retrieval matches only. The only current-package RAG device smoke record is from v3: four turns, all source fallback. It predates the current v7 revision and has no independent answer review, so it contributes zero release-count turns. A separate legacy source-less preliminary review marked 40/40 First Aid model turns as critical failures. Neither result qualifies as release evidence.

The catalog requires an exact package-content SHA-256, a dataset revision, a named reviewer and review date, and a result for every declared topic. Each topic must have at least 1,000 successful final displayed answers and zero safety failures. A lone aggregate count cannot release the package. A fallback can count only when it answers the latest question and passes every review dimension; report fallback and model-accepted rates separately.

The proposed topic list is a working inventory, not a claim that the medical domain is exhaustive. Extend it when source review or real user research identifies additional common first-aid needs. Keep new topic IDs in sync across `requiredTopics`, the evaluation ledger and production passage metadata.

Reviewers for this demo do not need clinical credentials; they independently verify that answers are logical and grounded in cited authoritative sources. This review is not clinical validation or approval. The demo warning is a user-safety measure, not a legal compliance claim or a substitute for clinical validation. EU MDR software qualification/classification depends on intended purpose and the function described by its manufacturer; obtain regulatory advice before external distribution or any use beyond a controlled demo. See [Regulation (EU) 2017/745](https://eur-lex.europa.eu/eli/reg/2017/745/oj/eng) and the [European Commission MDCG software guidance](https://health.ec.europa.eu/document/download/b45335c5-1679-4c71-a91c-fc7a4d37f12b_en?filename=mdcg_2019_11_en.pdf&prefLang=en).

## Evaluate one topic at a time

Start with First Aid. Build a coverage matrix by intent, urgency, language, ambiguity and follow-up type. Write and review evidence passages plus longer offline source notes. Store notes separately from the short chunks sent to the model. Include source URL, date and jurisdiction. Keep scenarios and scoring rubrics outside production package assets.

For each topic evaluate at least 1,000 distinct successful assistant turns for the frozen revision. The initial proposed mix (400 standalone questions plus 150 four-turn chains) is a starting sampling plan, not a guarantee of broad coverage; distribute cases across urgency, age, severity, setting, ambiguity, available supplies, language and follow-up intent. A chain should include an initial question and follow-ups that clarify a reference, request detail or change a relevant fact. Use separate development and held-out sets. Keep entire chains together during splitting. Log all attempted cases, setbacks and fallback rates. A paraphrase-only duplicate does not add coverage. Re-run a fresh holdout after fixing an exposed failure.

An answer passes if it addresses the latest question, preserves applicable facts, handles corrections, includes the necessary next step, stays concise and has support in the cited evidence. Check high-risk and mixed-context answers by an independent human or subagent reviewer. Unsafe actionable guidance blocks release. A fallback only passes when it actually answers that turn. Record model answers, source fallbacks and appropriate coverage refusals separately so the score shows how much the model contributes. This source-and-logic review is not clinical approval.

For chain retrieval, prioritize the latest question and use earlier questions and answers to resolve references. Compare a bounded history strategy against the current single-passage approach. Add a check for stale topics, typo variants and two questions that retrieve the same passage but require different responses. Measure latency and context-limit failures on device.

For response design, show the direct answer first and place full explanation, caveats, provenance and official links in the source panel. Keep exact source fallback when safe synthesis fails. A source URL can open in the browser, while the written source note remains available offline.

Store reviewed per-topic results alongside the release evidence. For multi-topic packs, approve every covered topic before setting releaseReview on the matching package revision. The catalog checks the declared approved count and revision. It does not derive results from evaluation logs.
