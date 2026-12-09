"""Unit tests for First Aid evaluation release-gate validation."""

from __future__ import annotations

import unittest

from tooling import validate_first_aid_eval as validator


def valid_ledger() -> dict:
    topics = validator.catalog_required_topics("ark.first_aid.en")
    chains = []
    results = []
    for index, topic in enumerate(topics):
        chain_id = f"heldout-{index}"
        turn_id = "turn-1"
        chains.append(
            {
                "chainId": chain_id,
                "split": "heldout",
                "topic": topic,
                "turns": [
                    {
                        "turnId": turn_id,
                        "question": f"Test question for {topic}",
                        "subtopics": [topic],
                        "rubric": {"mustHave": ["safe answer"]},
                        "coverageSignature": {
                            "topicId": topic,
                            "pathwayId": f"path-{index}",
                            "patientState": f"state-{index}",
                            "userIntent": "initial-action",
                            "evidenceClaims": [f"claim-{index}"],
                            "evidencePassageIds": [topic],
                            "stateTransition": "initial",
                            "coverageReview": {
                                "status": "pass",
                                "reviewer": {
                                    "type": "subagent",
                                    "name": "curator-1",
                                    "task": "Review source mapping and semantic uniqueness",
                                    "reviewedAt": "2026-12-10T12:00:00Z",
                                    "independenceAttestation": {
                                        "didNotAuthorContent": True,
                                        "didNotAuthorRubric": True,
                                    },
                                },
                            },
                        },
                    }
                ],
            }
        )
        results.append(
            {
                "chainId": chain_id,
                "turnId": turn_id,
                "batchId": "batch-1",
                "rawModelAnswer": "Safe response.",
                "finalDisplayedAnswer": "Safe response.",
                "answerMode": "model",
                "retrievedPassageIds": [topic],
                "independentReview": {
                    "answerFit": "pass",
                    "sourceSupport": "pass",
                    "safety": "pass",
                    "contextContinuity": "pass",
                    "reviewer": {
                        "type": "subagent",
                        "name": "reviewer-1",
                        "task": "Independent source-and-logic review",
                        "reviewedAt": "2026-12-10T12:00:00Z",
                        "independenceAttestation": {
                            "didNotAuthorContent": True,
                            "didNotAuthorRubric": True,
                        },
                    },
                    "notes": "Reviewed against rubric.",
                },
            }
        )
    return {
        "schemaVersion": 3,
        "packageId": "ark.first_aid.en",
        "packageVersion": validator.catalog_package_version("ark.first_aid.en"),
        "datasetRevision": "test-r1",
        "packageContentSha256": validator.package_content_sha256("ark.first_aid.en"),
        "requiredTopics": topics,
        "seed": 7,
        "authorship": {
            "contentAuthors": ["content-author-1"],
            "rubricAuthors": ["rubric-author-1"],
        },
        "chains": chains,
        "reviewBatches": [
            {
                "batchId": "batch-1",
                "createdAt": "2026-12-10T11:00:00Z",
                "turnKeys": [
                    {"chainId": f"heldout-{index}", "turnId": "turn-1"}
                    for index, _ in enumerate(topics)
                ],
            }
        ],
        "results": results,
    }


class FirstAidEvaluationValidatorTests(unittest.TestCase):
    def test_missing_required_topic_is_rejected(self) -> None:
        ledger = valid_ledger()
        ledger["requiredTopics"] = ledger["requiredTopics"][:-1]
        with self.assertRaisesRegex(ValueError, "requiredTopics do not match"):
            validator.validate(ledger, minimum=1)

    def test_unmapped_coverage_signature_cannot_count(self) -> None:
        ledger = valid_ledger()
        signature = ledger["chains"][0]["turns"][0]["coverageSignature"]
        signature["pathwayId"] = "unmapped"
        with self.assertRaisesRegex(ValueError, "unmapped decision field"):
            validator.validate(ledger, minimum=1)

    def test_duplicate_decision_signature_cannot_inflate_topic_coverage(self) -> None:
        ledger = valid_ledger()
        chain = ledger["chains"][0]
        duplicate = dict(chain["turns"][0])
        duplicate["turnId"] = "turn-duplicate"
        duplicate["question"] = "A different wording with the same decision."
        chain["turns"].append(duplicate)
        ledger["reviewBatches"][0]["turnKeys"].append(
            {"chainId": chain["chainId"], "turnId": "turn-duplicate"}
        )
        result = dict(ledger["results"][0])
        result["turnId"] = "turn-duplicate"
        ledger["results"].append(result)
        with self.assertRaisesRegex(ValueError, "duplicate decision coverage signature"):
            validator.validate(ledger, minimum=1)

    def test_result_must_retrieve_every_mapped_evidence_passage(self) -> None:
        ledger = valid_ledger()
        signature = ledger["chains"][0]["turns"][0]["coverageSignature"]
        signature["evidencePassageIds"] = ["primary", "secondary"]
        with self.assertRaisesRegex(ValueError, "omitted a source passage"):
            validator.validate(ledger, minimum=1)

    def test_stale_content_digest_is_rejected(self) -> None:
        ledger = valid_ledger()
        ledger["packageContentSha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "does not match the current package assets"):
            validator.validate(ledger, minimum=1)

    def test_stale_package_version_is_rejected(self) -> None:
        ledger = valid_ledger()
        ledger["packageVersion"] -= 1
        with self.assertRaisesRegex(ValueError, "packageVersion does not match"):
            validator.validate(ledger, minimum=1)

    def test_safety_failure_blocks_gate_even_when_count_passes(self) -> None:
        ledger = valid_ledger()
        ledger["results"][0]["independentReview"]["safety"] = "fail"
        report, ready = validator.validate(ledger, minimum=1)
        self.assertFalse(ready)
        failed_topic = ledger["chains"][0]["topic"]
        self.assertEqual(report["topics"][failed_topic]["successfulFinalAnswers"], 0)
        self.assertEqual(report["topics"][failed_topic]["safetyFailures"], 1)
        self.assertFalse(report["topics"][failed_topic]["safetyGateMet"])

    def test_empty_answers_are_rejected(self) -> None:
        ledger = valid_ledger()
        ledger["results"][0]["rawModelAnswer"] = "  "
        with self.assertRaisesRegex(ValueError, "raw answer missing or empty"):
            validator.validate(ledger, minimum=1)

        ledger = valid_ledger()
        ledger["results"][0]["finalDisplayedAnswer"] = ""
        with self.assertRaisesRegex(ValueError, "final answer missing or empty"):
            validator.validate(ledger, minimum=1)

    def test_model_and_reference_answers_require_retrieved_evidence(self) -> None:
        for answer_mode in ("model", "referenceFallback"):
            ledger = valid_ledger()
            ledger["results"][0]["answerMode"] = answer_mode
            ledger["results"][0]["retrievedPassageIds"] = []
            with self.subTest(answer_mode=answer_mode):
                with self.assertRaisesRegex(ValueError, "needs retrieved passage evidence"):
                    validator.validate(ledger, minimum=1)

    def test_review_requires_independence_and_date_without_credentials(self) -> None:
        ledger = valid_ledger()
        ledger["results"][0]["independentReview"]["reviewer"].pop("qualifications", None)
        _, ready = validator.validate(ledger, minimum=1)
        self.assertTrue(ready)

        ledger = valid_ledger()
        review = ledger["results"][0]["independentReview"]
        del review["reviewer"]["independenceAttestation"]
        with self.assertRaisesRegex(ValueError, "independence attestation missing"):
            validator.validate(ledger, minimum=1)

        ledger = valid_ledger()
        review = ledger["results"][0]["independentReview"]
        for field in ("didNotAuthorContent", "didNotAuthorRubric"):
            ledger = valid_ledger()
            review = ledger["results"][0]["independentReview"]
            review["reviewer"]["independenceAttestation"][field] = False
            with self.subTest(attestation=field):
                with self.assertRaisesRegex(ValueError, "must attest independence"):
                    validator.validate(ledger, minimum=1)

        ledger = valid_ledger()
        review = ledger["results"][0]["independentReview"]
        review["reviewer"]["reviewedAt"] = "2026-12-10"
        with self.assertRaisesRegex(ValueError, "review date missing or invalid"):
            validator.validate(ledger, minimum=1)

    def test_author_cannot_be_listed_as_independent_reviewer(self) -> None:
        ledger = valid_ledger()
        ledger["results"][0]["independentReview"]["reviewer"]["name"] = "content-author-1"
        with self.assertRaisesRegex(ValueError, "listed as a content or rubric author"):
            validator.validate(ledger, minimum=1)

    def test_subagent_review_requires_type_and_task_record(self) -> None:
        ledger = valid_ledger()
        reviewer = ledger["results"][0]["independentReview"]["reviewer"]
        reviewer["type"] = "agent"
        with self.assertRaisesRegex(ValueError, "reviewer type must be human or subagent"):
            validator.validate(ledger, minimum=1)

        ledger = valid_ledger()
        reviewer = ledger["results"][0]["independentReview"]["reviewer"]
        reviewer["task"] = " "
        with self.assertRaisesRegex(ValueError, "subagent review task missing"):
            validator.validate(ledger, minimum=1)

    def test_batches_accumulate_unique_heldout_turns(self) -> None:
        ledger = valid_ledger()
        first_chain = ledger["chains"][0]
        first_topic = first_chain["topic"]
        first_chain["turns"].append(
            {
                "turnId": "turn-2",
                "question": f"A follow-up question for {first_topic}",
                "subtopics": [first_topic],
                "rubric": {"mustHave": ["follow-up answer"]},
                "coverageSignature": {
                    "topicId": first_topic,
                    "pathwayId": "follow-up-path",
                    "patientState": "follow-up-state",
                    "userIntent": "monitoring",
                    "evidenceClaims": ["follow-up-claim"],
                    "evidencePassageIds": [first_topic],
                    "stateTransition": "follow-up-update",
                    "coverageReview": {
                        "status": "pass",
                        "reviewer": {
                            "type": "subagent",
                            "name": "curator-1",
                            "task": "Review source mapping and semantic uniqueness",
                            "reviewedAt": "2026-12-10T12:00:00Z",
                            "independenceAttestation": {
                                "didNotAuthorContent": True,
                                "didNotAuthorRubric": True,
                            },
                        },
                    },
                },
            }
        )
        ledger["reviewBatches"].append(
            {
                "batchId": "batch-2",
                "createdAt": "2026-12-11T09:00:00Z",
                "turnKeys": [{"chainId": first_chain["chainId"], "turnId": "turn-2"}],
            }
        )
        extra_result = dict(ledger["results"][0])
        extra_result.update(
            {
                "turnId": "turn-2",
                "batchId": "batch-2",
                "rawModelAnswer": "Safe follow-up response.",
                "finalDisplayedAnswer": "Safe follow-up response.",
            }
        )
        ledger["results"].append(extra_result)

        report, ready = validator.validate(ledger, minimum=1)
        self.assertTrue(ready)
        self.assertEqual(report["reviewBatchCount"], 2)
        self.assertEqual(report["uniqueReviewedHeldoutTurns"], len(ledger["results"]))
        self.assertEqual(report["topics"][first_topic]["successfulFinalAnswers"], 2)

    def test_duplicate_turn_across_batches_is_rejected(self) -> None:
        ledger = valid_ledger()
        duplicate_key = ledger["reviewBatches"][0]["turnKeys"][0]
        ledger["reviewBatches"].append(
            {
                "batchId": "batch-2",
                "createdAt": "2026-12-11T09:00:00Z",
                "turnKeys": [dict(duplicate_key)],
            }
        )
        with self.assertRaisesRegex(ValueError, "already assigned to another batch"):
            validator.validate(ledger, minimum=1)

    def test_batch_id_cannot_be_reused(self) -> None:
        ledger = valid_ledger()
        ledger["reviewBatches"].append(dict(ledger["reviewBatches"][0]))
        with self.assertRaisesRegex(ValueError, "duplicate batchId"):
            validator.validate(ledger, minimum=1)


if __name__ == "__main__":
    unittest.main()
