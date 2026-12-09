"""Tests for the pending-review packet exporter."""

from __future__ import annotations

import json
import unittest
from pathlib import Path
from typing import Any

from tooling.export_first_aid_review_packet import build_review_packet

REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
DIAGNOSTIC_PATH = (
    REPOSITORY_ROOT
    / "delivery/s26-ultra/ai-review/first-aid-eval/"
    "runtime-random-1173143025-topic-label-v2.json"
)


class FirstAidReviewPacketTests(unittest.TestCase):
    def setUp(self) -> None:
        self.evaluation: dict[str, Any] = json.loads(
            DIAGNOSTIC_PATH.read_text(encoding="utf-8-sig")
        )

    def test_exports_runtime_random_chains_as_pending_unreviewed_work(self) -> None:
        packet = build_review_packet(self.evaluation)
        turns = [turn for chain in packet["chains"] for turn in chain["turns"]]

        self.assertEqual(len(packet["topicsIncluded"]), 41)
        self.assertEqual(len(packet["chains"]), 41)
        self.assertEqual(len(turns), 164)
        self.assertEqual(packet["reviewStatus"], "pending_independent_review")
        self.assertFalse(packet["releaseEligible"])
        self.assertFalse(packet["expectedAnswersIncluded"])
        self.assertEqual(packet["independentReviewedSuccesses"], 0)
        self.assertTrue(all(turn["independentReview"]["status"] == "pending" for turn in turns))
        self.assertTrue(all(turn["finalDisplayedAnswer"] for turn in turns))
        self.assertTrue(all(turn["retrievedEvidence"] for turn in turns))
        self.assertFalse(any("expectedAnswer" in turn for turn in turns))

    def test_rejects_stale_package_revision(self) -> None:
        self.evaluation["packageVersion"] -= 1
        with self.assertRaisesRegex(ValueError, "version is stale"):
            build_review_packet(self.evaluation)

    def test_rejects_incomplete_or_nonrandomized_runs(self) -> None:
        self.evaluation["complete"] = False
        with self.assertRaisesRegex(ValueError, "complete diagnostic"):
            build_review_packet(self.evaluation)

        self.evaluation["complete"] = True
        self.evaluation["randomized"] = False
        with self.assertRaisesRegex(ValueError, "runtime-random"):
            build_review_packet(self.evaluation)


if __name__ == "__main__":
    unittest.main()
