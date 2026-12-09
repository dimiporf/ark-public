"""Structural checks for review-only First Aid enrichment candidates."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from tooling.validate_first_aid_eval import (
    catalog_required_topics,
    catalog_package_version,
    package_content_sha256,
)


ROOT = Path(__file__).resolve().parents[1]
CANDIDATE_PATH = (
    ROOT
    / "delivery/s26-ultra/ai-review/first-aid-eval/"
    "first-aid-v8-supplement-candidates.en.json"
)


class FirstAidContentCandidateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.candidate = json.loads(CANDIDATE_PATH.read_text(encoding="utf-8"))

    def test_candidate_targets_exact_current_base_revision(self) -> None:
        self.assertEqual(self.candidate["packageId"], "ark.first_aid.en")
        self.assertEqual(
            self.candidate["basePackageVersion"],
            catalog_package_version("ark.first_aid.en"),
        )
        self.assertEqual(
            self.candidate["basePackageContentSha256"],
            package_content_sha256("ark.first_aid.en"),
        )

    def test_candidates_are_unreviewed_and_ineligible_for_release(self) -> None:
        self.assertEqual(
            self.candidate["candidateRevision"], "v8-candidate-4-20261209"
        )
        self.assertEqual(self.candidate["reviewStatus"], "not_reviewed")
        self.assertTrue(self.candidate["independentSourceLogicReviewRequired"])
        self.assertFalse(self.candidate["clinicalReviewRequired"])
        self.assertEqual(self.candidate["clinicalApprovalStatus"], "not_claimed")
        self.assertFalse(self.candidate["releaseEligible"])
        self.assertFalse(self.candidate["retrievalEligible"])
        self.assertFalse(self.candidate["expectedAnswersIncluded"])
        for passage in self.candidate["passages"]:
            self.assertEqual(passage["reviewStatus"], "not_reviewed")
            self.assertEqual(passage["clinicalStatus"], "not_clinically_validated")
            self.assertFalse(passage["retrievalEligible"])

    def test_candidates_have_valid_topics_sources_and_unique_ids(self) -> None:
        required_topics = set(catalog_required_topics("ark.first_aid.en"))
        passages = self.candidate["passages"]
        self.assertGreaterEqual(len(passages), 8)
        self.assertEqual(
            len({passage["id"] for passage in passages}), len(passages)
        )
        for passage in passages:
            self.assertIn(passage["topicId"], required_topics)
            self.assertTrue(passage["terms"])
            self.assertTrue(passage["text"].strip())
            self.assertTrue(passage["source"].strip())
            self.assertTrue(passage["url"].startswith("https://"))
            for url in passage.get("additionalSources", []):
                self.assertTrue(url.startswith("https://"))

    def test_follow_up_gaps_have_explicit_review_only_candidates(self) -> None:
        passages = {passage["id"]: passage for passage in self.candidate["passages"]}
        expected = {
            "scene-safety-emergency-call-handoff-candidate",
            "adult-child-choking-after-relief-candidate",
            "infant-choking-after-relief-candidate",
            "poisoning-monitoring-while-waiting-candidate",
            "severe-bleeding-shock-recognition-candidate",
            "burn-cooling-hypothermia-caution-candidate",
            "electrical-injury-downed-line-boundary-candidate",
        }
        self.assertTrue(expected.issubset(passages))
        for passage_id in expected:
            passage = passages[passage_id]
            self.assertEqual(passage["risk"], "emergency")
            self.assertTrue(passage.get("jurisdiction", "").strip())
            self.assertFalse(passage["retrievalEligible"])

    def test_handoff_candidate_is_optional_and_jurisdiction_qualified(self) -> None:
        passage = next(
            item
            for item in self.candidate["passages"]
            if item["id"] == "scene-safety-emergency-call-handoff-candidate"
        )
        self.assertIn("not treat this list as a script", passage["text"])
        self.assertIn("delay the call or first aid", passage["text"])
        self.assertIn("In England, NHS guidance", passage["text"])
        self.assertNotIn("swast.nhs.uk", passage["url"])
        self.assertNotIn("swast.nhs.uk", passage.get("additionalSources", []))
        self.assertFalse(passage["retrievalEligible"])

    def test_revision_two_addresses_reviewed_high_risk_omissions(self) -> None:
        passages = {passage["id"]: passage for passage in self.candidate["passages"]}
        poisoning = passages["poisoning-exposure-route-follow-up-candidate"]["text"]
        self.assertIn("For a swallowed substance, contact a poison expert", poisoning)
        self.assertIn("do not infer an oral remedy", poisoning)

        anaphylaxis = passages["anaphylaxis-second-injector-follow-up-candidate"]["text"]
        self.assertIn("after the first injector", anaphylaxis)
        self.assertIn("call 999 immediately", anaphylaxis)
        self.assertIn("immediate hospital treatment", anaphylaxis)
        self.assertIn("raise their shoulders", anaphylaxis)
        self.assertIn("lie on their left side", anaphylaxis)

        hypoglycemia = passages["hypoglycemia-unresponsive-follow-up-candidate"]["text"]
        self.assertIn("recovery position", hypoglycemia)
        self.assertIn("Do not assume unconsciousness", hypoglycemia)

        downed = passages["electrical-injury-downed-line-boundary-candidate"]["text"]
        self.assertIn("if a line falls across a moving vehicle", downed)
        self.assertIn("if the vehicle stalls, remain inside", downed)
        self.assertIn("do not turn off the ignition", downed)

        electrical = passages["electrical-injury-scene-safety-follow-up-candidate"]["text"]
        self.assertIn("call local emergency medical services immediately", electrical)
        self.assertLess(
            electrical.index("call local emergency medical services"),
            electrical.index("switch off power"),
        )

    def test_candidate_content_is_english_only(self) -> None:
        serialized = json.dumps(self.candidate, ensure_ascii=False)
        self.assertFalse(any("\u0370" <= char <= "\u03ff" for char in serialized))
        self.assertFalse(any("\u1f00" <= char <= "\u1fff" for char in serialized))


if __name__ == "__main__":
    unittest.main()
