"""Structural checks for source-mapped, review-only First Aid pathway drafts."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from tooling.validate_first_aid_eval import (
    catalog_package_version,
    package_content_sha256,
)


ROOT = Path(__file__).resolve().parents[1]
PATHWAY_PATH = (
    ROOT
    / "delivery/s26-ultra/ai-review/first-aid-eval/"
    "low-capacity-source-mapped-pathway-candidates-revision4.en.json"
)


class FirstAidPathwayCandidateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.data = json.loads(PATHWAY_PATH.read_text(encoding="utf-8"))

    def test_artifact_is_bound_to_current_first_aid_revision_and_not_releasable(self) -> None:
        self.assertEqual(self.data["packageId"], "ark.first_aid.en")
        self.assertEqual(
            self.data["packageVersion"], catalog_package_version("ark.first_aid.en")
        )
        self.assertEqual(
            self.data["packageContentSha256"],
            package_content_sha256("ark.first_aid.en"),
        )
        self.assertFalse(self.data["generationReady"])
        self.assertFalse(self.data["retrievalEligible"])
        self.assertFalse(self.data["releaseEligible"])

    def test_three_bottleneck_topics_have_nineteen_review_only_branches(self) -> None:
        pathways = self.data["pathways"]
        self.assertEqual(len(pathways), 19)
        self.assertEqual(
            {item["topicId"] for item in pathways},
            {"heart-attack", "electrical-injury", "pediatric-fever"},
        )
        ids = [item["pathwayId"] for item in pathways]
        self.assertEqual(len(ids), len(set(ids)))
        for item in pathways:
            self.assertIn(
                item["reviewStatus"],
                {
                    "source_mapped_candidate_not_independently_reviewed",
                    "blocked_pending_official_source_conflict_resolution",
                },
            )
            self.assertTrue(item["supportedUserIntents"])
            self.assertTrue(item["allowedStateTransitions"])
            self.assertTrue(item["evidenceClaimIds"])
            self.assertTrue(item["compatibilityInvariants"])

    def test_every_pathway_source_is_present_and_jurisdiction_qualified(self) -> None:
        sources = self.data["sources"]
        for pathway in self.data["pathways"]:
            self.assertTrue(pathway["sourceIds"])
            for source_id in pathway["sourceIds"]:
                self.assertIn(source_id, sources)
                self.assertTrue(sources[source_id]["url"].startswith("https://"))
                self.assertTrue(sources[source_id]["jurisdiction"].strip())

    def test_claim_ids_map_to_review_only_source_sections(self) -> None:
        registry = self.data["claimRegistry"]
        claims = registry["claims"]
        referenced = {
            claim_id
            for pathway in self.data["pathways"]
            for claim_id in pathway["evidenceClaimIds"]
        }
        self.assertEqual(set(claims), referenced)
        for claim_id, claim in claims.items():
            self.assertTrue(claim["sourceIds"], claim_id)
            self.assertTrue(claim["sourceSection"].strip(), claim_id)
            self.assertTrue(claim.get("claimText", "").strip(), claim_id)
            self.assertTrue(claim.get("sourceAnchor", {}).get("headingPath"), claim_id)
            self.assertNotIn("approved", claim["claimTextReviewStatus"], claim_id)
            self.assertTrue(set(claim["sourceIds"]).issubset(set(self.data["sources"])))

        for pathway in self.data["pathways"]:
            mapped_sources = {
                source_id
                for claim_id in pathway["evidenceClaimIds"]
                for source_id in claims[claim_id]["sourceIds"]
            }
            self.assertTrue(mapped_sources.issubset(set(pathway["sourceIds"])))

    def test_pediatric_age_routes_do_not_overlap_at_three_month_boundary(self) -> None:
        pathways = {item["pathwayId"]: item for item in self.data["pathways"]}
        uk_under3 = pathways["pediatric-fever-uk-under-3m"]["routeGuard"]["ageMonths"]
        uk_3to6 = pathways["pediatric-fever-uk-3-to-6m"]["routeGuard"]["ageMonths"]
        us_under3 = pathways["pediatric-fever-us-under-3m"]["routeGuard"]["ageMonths"]
        us_3to6 = pathways["pediatric-fever-us-3-to-6m"]["routeGuard"]["ageMonths"]
        self.assertEqual(uk_under3["maxExclusive"], uk_3to6["minInclusive"])
        self.assertEqual(us_under3["maxInclusive"], us_3to6["minExclusive"])
        self.assertNotIn("seizure_safety", pathways["pediatric-fever-first-seizure-red-flag"]["supportedUserIntents"])

    def test_high_risk_jurisdiction_branches_are_not_merged(self) -> None:
        pathways = {item["pathwayId"]: item for item in self.data["pathways"]}
        self.assertIn("heart-attack-aspirin-us-aha-arc-2024", pathways)
        self.assertIn("heart-attack-aspirin-uk-nhs", pathways)
        self.assertIn("electrical-vehicle-contact", pathways)
        self.assertIn("electrical-lightning-strike", pathways)
        self.assertIn("pediatric-fever-uk-under-3m", pathways)
        self.assertIn("pediatric-fever-us-under-3m", pathways)
        self.assertTrue(
            any(
                "never merge" in rule
                for rule in pathways["heart-attack-aspirin-us-aha-arc-2024"]["compatibilityInvariants"]
            )
        )

    def test_electrical_routes_require_event_specific_guards(self) -> None:
        pathways = {
            item["pathwayId"]: item
            for item in self.data["pathways"]
            if item["topicId"] == "electrical-injury"
        }
        required = {
            "electrical-downed-line-open-area": ("hazard", "environment", "US_CDC"),
            "electrical-household-appliance": ("hazard", "environment", "UK_ELECTRICAL_SAFETY_FIRST"),
            "electrical-lightning-strike": ("hazard", "event", "US_CDC"),
            "electrical-unknown-live-source": ("hazard", "sourceStatus", "US_CDC"),
            "electrical-vehicle-contact": ("hazard", "occupantState", "US_CDC"),
            "electrical-water-or-flood": ("hazard", "waterState", "US_CDC"),
        }
        for pathway_id, (*fields, jurisdiction) in required.items():
            guard = pathways[pathway_id]["routeGuard"]
            self.assertTrue(all(field in guard for field in fields), pathway_id)
            self.assertEqual(guard["jurisdiction"], jurisdiction, pathway_id)
            clauses = guard.get("allOf")
            self.assertTrue(clauses, pathway_id)
            self.assertTrue(all("field" in clause and "equals" in clause for clause in clauses), pathway_id)
            self.assertTrue(guard.get("failClosedOnUnknown"), pathway_id)

    def test_review_revision_fixes_known_source_anchor_errors(self) -> None:
        claims = self.data["claimRegistry"]["claims"]
        self.assertIn("Inside the home", claims["el-electrical-water-isolation"]["sourceSection"])
        self.assertIn("Lightning strike injuries", claims["lightning-safe-to-touch-victim"]["sourceSection"])
        self.assertIn("Checking a high temperature", claims["fever-measurement-method"]["sourceSection"])
        self.assertIn("Immediate action required", claims["fever-nhs-under-3m"]["sourceSection"])
        self.assertNotIn("fever-nhs-measurement-method", claims)
        self.assertEqual(claims["fever-nhs-under-3m"]["sourceIds"], ["nhs-child-urgent"])

    def test_conflicted_nhs_fever_thresholds_fail_closed(self) -> None:
        pathways = {item["pathwayId"]: item for item in self.data["pathways"]}
        for pathway_id in ("pediatric-fever-uk-under-3m", "pediatric-fever-uk-3-to-6m"):
            pathway = pathways[pathway_id]
            self.assertEqual(pathway["reviewStatus"], "blocked_pending_official_source_conflict_resolution")
            self.assertIn("blockedReason", pathway["routeGuard"])
            self.assertIn("FAIL CLOSED", " ".join(pathway["compatibilityInvariants"]))

    def test_cardiac_arrest_path_does_not_claim_unsupported_aed_guidance(self) -> None:
        pathway = next(item for item in self.data["pathways"] if item["pathwayId"] == "heart-attack-cardiac-arrest-transition")
        self.assertNotIn("aed_branch", pathway["supportedUserIntents"])
        self.assertNotIn("aed_available", pathway["initialStateVariables"])
        self.assertEqual(pathway["allowedStateTransitions"], ["responsive_and_breathing_to_unresponsive_and_not_breathing"])

    def _pathway(self, pathway_id: str) -> dict:
        return next(item for item in self.data["pathways"] if item["pathwayId"] == pathway_id)


if __name__ == "__main__":
    unittest.main()
