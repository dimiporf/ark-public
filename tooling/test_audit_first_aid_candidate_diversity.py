"""Tests for the read-only First Aid candidate diversity audit."""

from __future__ import annotations

import copy
import unittest

from tooling.audit_first_aid_candidate_diversity import audit_artifact


def chain(chain_id: str, question: str, context: str, **extra: object) -> dict:
    return {
        "chainId": chain_id,
        "topic": "severe-bleeding",
        "turns": [{"turnId": "turn-1", "question": question, "contextSnapshot": context}],
        **extra,
    }


class FirstAidCandidateDiversityAuditTests(unittest.TestCase):
    def test_exact_duplicate_ignores_case_punctuation_and_whitespace(self) -> None:
        artifact = {
            "chains": [
                chain("case-a", "What should I do now?", "Adult. Heavy bleeding."),
                chain("case-b", "  WHAT should I do now!!! ", "adult heavy   bleeding"),
            ]
        }

        report = audit_artifact(artifact)

        self.assertEqual(
            report["exactQuestionContextDuplicates"],
            [{"topic": "severe-bleeding", "chainIds": ["case-a", "case-b"]}],
        )
        self.assertFalse(report["releaseEligible"])

    def test_identical_case_features_are_flagged_even_with_different_questions(self) -> None:
        features_a = {
            "presentation": "spurting blood",
            "constraint": "no first aid kit",
            "turnIntent": ["initial response", "call for help"],
        }
        features_b = {
            "turnIntent": ["initial response", "call for help"],
            "constraint": "NO FIRST AID KIT!",
            "presentation": "Spurting blood.",
        }
        artifact = {
            "chains": [
                chain("case-a", "How can I help?", "Adult at home", caseFeatures=features_a),
                chain("case-b", "What steps are safe?", "Adult outside", caseFeatures=features_b),
            ]
        }

        report = audit_artifact(artifact)

        self.assertEqual(
            report["identicalCaseFeatureDuplicates"],
            [{"topic": "severe-bleeding", "chainIds": ["case-a", "case-b"]}],
        )
        self.assertEqual(report["exactQuestionContextDuplicates"], [])

    def test_generated_scenario_fields_ignore_review_metadata(self) -> None:
        scenario = {
            "age": "adult",
            "setting": "a hiking trail",
            "initial": "a person has severe bleeding from a leg wound",
            "status": "bleeding continues",
            "constraint": "no first aid kit is available",
            "clarification": "what can I safely use",
            "topicId": "severe-bleeding",
            "reviewStatus": "not_reviewed",
            "reviewNote": "First generated draft",
        }
        updated_metadata = {
            **scenario,
            "reviewStatus": "pending_review",
            "reviewNote": "Second generated draft",
        }
        artifact = {
            "chains": [
                chain("generated-a", "How can I help?", "Adult on a trail", scenario=scenario),
                chain("generated-b", "What is safe to do?", "Adult outside", scenario=updated_metadata),
            ]
        }

        report = audit_artifact(artifact)

        self.assertEqual(
            report["identicalCaseFeatureDuplicates"],
            [{"topic": "severe-bleeding", "chainIds": ["generated-a", "generated-b"]}],
        )

    def test_duplicate_matches_are_topic_scoped_and_semantics_remain_manual(self) -> None:
        first = chain("bleeding-a", "What now?", "Adult. Bleeding.")
        second = chain("bleeding-b", "What now?", "Adult. Bleeding.")
        other_topic = copy.deepcopy(second)
        other_topic["chainId"] = "burn-a"
        other_topic["topic"] = "burns"
        artifact = {"chains": [first, second, other_topic]}

        report = audit_artifact(artifact)

        self.assertEqual(len(report["exactQuestionContextDuplicates"]), 1)
        self.assertEqual(report["semanticSimilarity"], "not_assessed")
        self.assertTrue(report["manualReviewRequired"])
        self.assertTrue(report["duplicateGroupsRequireHumanResolution"])
        self.assertFalse(report["reviewedSuccessCountsChanged"])

    def test_audit_does_not_mutate_input_artifact(self) -> None:
        artifact = {"chains": [chain("case-a", "What now?", "Adult. Bleeding.")]}
        original = copy.deepcopy(artifact)

        audit_artifact(artifact)

        self.assertEqual(artifact, original)


if __name__ == "__main__":
    unittest.main()
