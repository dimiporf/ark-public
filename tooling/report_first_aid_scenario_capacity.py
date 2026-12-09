#!/usr/bin/env python3
"""Report authored First Aid profile capacity without generating test chains."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
if str(REPOSITORY_ROOT) not in sys.path:
    sys.path.insert(0, str(REPOSITORY_ROOT))

from tooling.generate_first_aid_review_chains import (
    PACKAGE_ID,
    PROFILES,
    _enumerate_profiles,
    load_required_topics,
)
from tooling.validate_first_aid_eval import package_content_sha256

PACKAGE_PATH = REPOSITORY_ROOT / "assets/modules/first_aid.en.json"
TARGET_CHAINS_PER_TOPIC = 250
TURNS_PER_CHAIN = 4


def _unique_option_count(values: list[str]) -> int:
    return len({" ".join(value.casefold().split()) for value in values})


def _dimension_counts(profile: dict[str, Any]) -> dict[str, int]:
    if "variants" in profile:
        return {"explicitScenarioVariants": len(profile["variants"])}
    return {
        "age": _unique_option_count(profile["age"]),
        "setting": _unique_option_count(profile["settings"]),
        "initialPresentation": _unique_option_count(profile["initial"]),
        "currentStatus": _unique_option_count(profile["status"]),
        "worseningUpdate": _unique_option_count(profile["worsening"]),
        "pairedConstraintAndClarification": len(
            {
                (
                    " ".join(constraint.casefold().split()),
                    " ".join(clarification.casefold().split()),
                )
                for constraint, clarification in zip(
                    profile["constraint"], profile["clarification"], strict=True
                )
            }
        ),
    }


def build_capacity_report() -> dict[str, Any]:
    required_topics, package_version, _ = load_required_topics()
    catalog_topics = set(required_topics)
    profile_topics = set(PROFILES)
    if catalog_topics != profile_topics:
        raise ValueError(
            "Profile topics do not match the catalog: "
            f"missing={sorted(catalog_topics - profile_topics)}, "
            f"stale={sorted(profile_topics - catalog_topics)}"
        )

    pack = json.loads(PACKAGE_PATH.read_text(encoding="utf-8-sig"))
    passage_by_topic = {
        passage["topicId"]: passage for passage in pack.get("passages", [])
    }
    topics: dict[str, Any] = {}
    for topic_id in required_topics:
        profile = PROFILES[topic_id]
        scenario_cap = len(_enumerate_profiles(topic_id))
        passage = passage_by_topic.get(topic_id, {})
        topics[topic_id] = {
            "authoredProfileCombinationCap": scenario_cap,
            "maximumCandidateTurnsAtFourTurnsPerChain": scenario_cap * TURNS_PER_CHAIN,
            "targetChains": TARGET_CHAINS_PER_TOPIC,
            "targetCandidateTurns": TARGET_CHAINS_PER_TOPIC * TURNS_PER_CHAIN,
            "chainShortfall": max(0, TARGET_CHAINS_PER_TOPIC - scenario_cap),
            "candidateTurnShortfall": max(
                0, TARGET_CHAINS_PER_TOPIC * TURNS_PER_CHAIN - scenario_cap * TURNS_PER_CHAIN
            ),
            "dimensions": _dimension_counts(profile),
            "topicSource": passage.get("source"),
            "topicSourceUrl": passage.get("url"),
            "everyDimensionHasSourceMapping": False,
            "combinationCompatibilityReviewed": False,
            "sourceBackedGenerationReady": False,
            "reason": (
                f"The current profile defines {scenario_cap} unique structured combinations. "
                "Profile options lack per-option source evidence and the cross-product has "
                "no reviewed compatibility constraints, so expanding it to 250 would risk "
                "unsupported or incoherent cases."
            ),
        }

    capacities = sorted(
        topic["authoredProfileCombinationCap"] for topic in topics.values()
    )
    return {
        "schemaVersion": 1,
        "artifactType": "first_aid_scenario_profile_capacity_report",
        "packageId": PACKAGE_ID,
        "packageVersion": package_version,
        "packageContentSha256": package_content_sha256(PACKAGE_ID),
        "targetChainsPerTopic": TARGET_CHAINS_PER_TOPIC,
        "turnsPerChain": TURNS_PER_CHAIN,
        "requiredTopicCount": len(required_topics),
        "profileCombinationCapMin": min(capacities),
        "profileCombinationCapMedian": capacities[len(capacities) // 2],
        "profileCombinationCapMax": max(capacities),
        "topicsMeetingTarget": sum(
            topic["authoredProfileCombinationCap"] >= TARGET_CHAINS_PER_TOPIC
            for topic in topics.values()
        ),
        "chainsGenerated": 0,
        "reviewedSuccessCountsChanged": False,
        "releaseEligible": False,
        "sourceBackedGenerationReady": False,
        "nextRequiredWork": [
            "Map each scenario dimension value to a cited source passage or source section.",
            "Review allowed cross-dimension combinations for coherent, source-supported cases.",
            "Expand topic profiles only with source-backed facts and distinct user intents.",
            "Run duplicate screening and independent human/subagent review before freezing held-out data.",
        ],
        "topics": topics,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, help="Optional JSON report destination")
    args = parser.parse_args()
    report = build_capacity_report()
    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered, encoding="utf-8")
    else:
        print(rendered, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
