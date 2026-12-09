"""Tests for exact First Aid profile capacity reporting."""

from __future__ import annotations

import unittest

from tooling.report_first_aid_scenario_capacity import build_capacity_report


class FirstAidScenarioCapacityReportTests(unittest.TestCase):
    def test_reports_current_unique_profile_caps_for_all_topics(self) -> None:
        report = build_capacity_report()

        self.assertEqual(report["requiredTopicCount"], 41)
        self.assertEqual(len(report["topics"]), 41)
        self.assertEqual(report["profileCombinationCapMin"], 2)
        self.assertEqual(report["profileCombinationCapMedian"], 32)
        self.assertEqual(report["profileCombinationCapMax"], 64)
        self.assertEqual(report["topicsMeetingTarget"], 0)
        self.assertEqual(
            report["topics"]["heart-attack"]["authoredProfileCombinationCap"], 2
        )
        self.assertEqual(
            report["topics"]["electrical-injury"]["authoredProfileCombinationCap"], 2
        )
        self.assertEqual(
            report["topics"]["pediatric-fever"]["authoredProfileCombinationCap"], 2
        )
        self.assertEqual(
            report["topics"]["adult-child-choking"]["authoredProfileCombinationCap"], 64
        )
        self.assertEqual(
            report["topics"]["infant-choking"]["authoredProfileCombinationCap"], 64
        )

    def test_report_explains_source_readiness_and_does_not_change_counts(self) -> None:
        report = build_capacity_report()

        self.assertEqual(report["chainsGenerated"], 0)
        self.assertFalse(report["reviewedSuccessCountsChanged"])
        self.assertFalse(report["releaseEligible"])
        self.assertFalse(report["sourceBackedGenerationReady"])
        for topic_id, topic in report["topics"].items():
            self.assertFalse(topic["everyDimensionHasSourceMapping"], topic_id)
            self.assertFalse(topic["combinationCompatibilityReviewed"], topic_id)
            self.assertFalse(topic["sourceBackedGenerationReady"], topic_id)
            self.assertTrue(topic["topicSourceUrl"].startswith("https://"), topic_id)
            self.assertIn("lack per-option source evidence", topic["reason"])


if __name__ == "__main__":
    unittest.main()
