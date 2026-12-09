"""Tests for the review-only First Aid chain candidate generator."""

from __future__ import annotations

import unittest

from tooling import generate_first_aid_review_chains as generator
from tooling import validate_first_aid_eval as validator
from tooling.audit_first_aid_candidate_diversity import audit_artifact


class FirstAidReviewChainGeneratorTests(unittest.TestCase):
    def test_seed_reproduces_identical_artifact(self) -> None:
        self.assertEqual(generator.generate_chains(731), generator.generate_chains(731))

    def test_different_seeds_change_generated_prompts(self) -> None:
        first = generator.generate_chains(731)
        second = generator.generate_chains(944)
        first_prompts = {
            chain["topic"]: [turn["question"] for turn in chain["turns"]]
            for chain in first["chains"]
        }
        second_prompts = {
            chain["topic"]: [turn["question"] for turn in chain["turns"]]
            for chain in second["chains"]
        }
        self.assertNotEqual(first_prompts, second_prompts)

    def test_covers_all_current_required_topics_and_is_english_only(self) -> None:
        artifact = generator.generate_chains(731)
        required_topics, package_version, _ = generator.load_required_topics()
        self.assertEqual(artifact["packageVersion"], package_version)
        self.assertEqual(
            {chain["topic"] for chain in artifact["chains"]}, set(required_topics)
        )
        self.assertEqual(len(artifact["chains"]), len(required_topics))
        self.assertEqual(
            artifact["packageContentSha256"],
            validator.package_content_sha256("ark.first_aid.en"),
        )
        combined_text = str(artifact)
        for character in combined_text:
            self.assertFalse(
                0x0370 <= ord(character) <= 0x03FF
                or 0x1F00 <= ord(character) <= 0x1FFF,
                f"non-English Greek text found: {character!r}",
            )

    def test_question_context_pairs_are_unique(self) -> None:
        artifact = generator.generate_chains(731)
        pairs = [
            (turn["contextSnapshot"], turn["question"])
            for chain in artifact["chains"]
            for turn in chain["turns"]
        ]
        self.assertEqual(len(pairs), len(set(pairs)))

    def test_prompts_do_not_repeat_the_subject_or_malformed_status_intro(self) -> None:
        artifact = generator.generate_chains(731)
        for chain in artifact["chains"]:
            prompts = [turn["question"].lower() for turn in chain["turns"]]
            self.assertIn("scenario details (age:", prompts[0])
            self.assertTrue(
                prompts[1].startswith("follow-up detail:")
                or prompts[1].startswith("while i follow those steps,")
            )
            self.assertIn("constraint:", prompts[3])
            self.assertNotIn("is now the person is", prompts[1])
            self.assertNotIn("is now the infant is", prompts[1])

    def test_four_turn_chains_preserve_dependencies_and_review_only_status(self) -> None:
        artifact = generator.generate_chains(731)
        self.assertFalse(artifact["releaseEligible"])
        self.assertFalse(artifact["expectedAnswersIncluded"])
        self.assertEqual(artifact["reviewStatus"], "not_reviewed")
        expected_dependencies = [
            [],
            ["turn-1"],
            ["turn-1", "turn-2"],
            ["turn-1", "turn-2", "turn-3"],
        ]
        expected_types = list(generator.TURN_TYPES)
        for chain in artifact["chains"]:
            self.assertEqual(chain["split"], "unassigned_review_only")
            self.assertEqual(chain["reviewStatus"], "not_reviewed")
            self.assertIsNone(chain["expectedAnswer"])
            turns = chain["turns"]
            self.assertEqual(len(turns), 4)
            self.assertEqual([turn["turnType"] for turn in turns], expected_types)
            self.assertEqual(
                [turn["dependsOnTurnIds"] for turn in turns], expected_dependencies
            )
            contexts = [turn["contextSnapshot"] for turn in turns]
            self.assertEqual(contexts, sorted(contexts, key=len))
            for turn in turns:
                self.assertEqual(turn["reviewStatus"], "not_reviewed")
                self.assertEqual(
                    turn["coverageSignature"]["coverageReview"]["status"],
                    "unreviewed",
                )
                self.assertEqual(turn["coverageSignature"]["pathwayId"], "unmapped")
                self.assertFalse(turn["coverageSignature"]["evidencePassageIds"])
                self.assertEqual(
                    set(turn["rubric"]) - {"scenarioTopicId", "turnType"},
                    {
                        "answerFit",
                        "sourceSupport",
                        "safety",
                        "contextContinuity",
                    },
                )
                self.assertNotIn("expectedAnswer", turn)

    def test_combinatorial_generation_is_deterministic_and_semantic_review_only(self) -> None:
        first = generator.generate_combinatorial_chains(per_topic=1)
        second = generator.generate_combinatorial_chains(per_topic=1)

        self.assertEqual(first, second)
        self.assertEqual(
            first["generationMethod"], "deterministic_profile_cartesian_product"
        )
        self.assertTrue(first["semanticReviewRequired"])
        self.assertEqual(first["reviewStatus"], "not_reviewed")
        self.assertFalse(first["releaseEligible"])
        self.assertFalse(first["expectedAnswersIncluded"])
        required_topics, _, _ = generator.load_required_topics()
        self.assertEqual(len(first["chains"]), len(required_topics))
        self.assertEqual(set(first["generatedChainsByTopic"].values()), {1})
        for chain in first["chains"]:
            self.assertEqual(chain["split"], "unassigned_review_only")
            self.assertTrue(chain["semanticReviewRequired"])
            self.assertEqual(chain["reviewStatus"], "not_reviewed")
            self.assertEqual(len(chain["turns"]), 4)
            self.assertTrue(chain["caseFeatures"])

    def test_combinatorial_space_capacity_is_reported_without_repeating_profiles(self) -> None:
        artifact = generator.generate_combinatorial_chains()

        self.assertEqual(artifact["generatedChainsByTopic"], artifact["availableProfileCombinationsByTopic"])
        for topic_id, chain_count in artifact["generatedChainsByTopic"].items():
            topic_chains = [chain for chain in artifact["chains"] if chain["topic"] == topic_id]
            features = [str(sorted(chain["caseFeatures"].items())) for chain in topic_chains]
            self.assertEqual(len(features), chain_count)
            self.assertEqual(len(set(features)), chain_count, topic_id)

        audit = audit_artifact(artifact)
        self.assertEqual(audit["exactQuestionContextDuplicates"], [])
        self.assertEqual(audit["identicalCaseFeatureDuplicates"], [])
        self.assertEqual(audit["semanticSimilarity"], "not_assessed")
        self.assertTrue(audit["manualReviewRequired"])

    def test_combinatorial_generation_rejects_more_than_authored_profile_space(self) -> None:
        capacity = len(generator._enumerate_profiles("electrical-injury"))
        with self.assertRaisesRegex(ValueError, f"only {capacity} authored profile combinations"):
            generator.generate_combinatorial_chains(per_topic=capacity + 1)


if __name__ == "__main__":
    unittest.main()
