#!/usr/bin/env python3
"""Read-only duplicate and manual-review audit for First Aid chain artifacts."""

from __future__ import annotations

import argparse
import json
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path
from typing import Any

SCENARIO_METADATA_KEYS = {"topicId", "reviewStatus", "reviewNote"}


def _normalize_text(value: str) -> str:
    """Normalize case, Unicode form, punctuation, and whitespace for exact matching."""
    normalized = unicodedata.normalize("NFKC", value).casefold()
    normalized = "".join(
        " " if unicodedata.category(character).startswith("P") else character
        for character in normalized
    )
    return " ".join(normalized.split())


def _canonical(value: Any) -> Any:
    """Canonicalize optional structured case features without reordering arrays."""
    if isinstance(value, str):
        return _normalize_text(value)
    if isinstance(value, dict):
        return {
            str(key): _canonical(item)
            for key, item in sorted(value.items(), key=lambda pair: str(pair[0]))
        }
    if isinstance(value, list):
        return [_canonical(item) for item in value]
    return value


def _chain_fingerprints(chain: dict[str, Any]) -> tuple[str, str | None]:
    turns = chain.get("turns")
    if not isinstance(turns, list) or not turns:
        raise ValueError(f"Chain has no non-empty turns: {chain.get('chainId', '<unknown>')}")

    normalized_turns = []
    for turn in turns:
        if not isinstance(turn, dict) or not isinstance(turn.get("question"), str):
            raise ValueError(
                f"Chain has a turn without a question: {chain.get('chainId', '<unknown>')}"
            )
        context = turn.get("contextSnapshot", "")
        if not isinstance(context, str):
            context = json.dumps(_canonical(context), ensure_ascii=False, sort_keys=True)
        normalized_turns.append(
            {
                "question": _normalize_text(turn["question"]),
                "context": _normalize_text(context),
            }
        )
    question_context_fingerprint = json.dumps(
        normalized_turns, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    )

    features = chain.get("caseFeatures")
    if not isinstance(features, dict) or not features:
        scenario = chain.get("scenario")
        if isinstance(scenario, dict):
            features = {
                key: value
                for key, value in scenario.items()
                if key not in SCENARIO_METADATA_KEYS
            }
    if not isinstance(features, dict) or not features:
        return question_context_fingerprint, None
    feature_fingerprint = json.dumps(
        _canonical(features), ensure_ascii=False, sort_keys=True, separators=(",", ":")
    )
    return question_context_fingerprint, feature_fingerprint


def audit_artifact(artifact: dict[str, Any], source: str = "<memory>") -> dict[str, Any]:
    """Group exact normalized duplicates by topic and require human semantic review."""
    chains = artifact.get("chains")
    if not isinstance(chains, list):
        raise ValueError("Artifact must contain a chains list.")

    question_groups: dict[tuple[str, str], list[str]] = defaultdict(list)
    feature_groups: dict[tuple[str, str], list[str]] = defaultdict(list)
    topic_chains: dict[str, list[str]] = defaultdict(list)

    for chain in chains:
        if not isinstance(chain, dict):
            raise ValueError("Every chain must be an object.")
        chain_id = chain.get("chainId")
        topic = chain.get("topic")
        if not isinstance(chain_id, str) or not chain_id.strip():
            raise ValueError("Every chain must have a non-empty chainId.")
        if not isinstance(topic, str) or not topic.strip():
            raise ValueError(f"Chain {chain_id} must have a non-empty topic.")
        question_fingerprint, feature_fingerprint = _chain_fingerprints(chain)
        topic_chains[topic].append(chain_id)
        question_groups[(topic, question_fingerprint)].append(chain_id)
        if feature_fingerprint is not None:
            feature_groups[(topic, feature_fingerprint)].append(chain_id)

    question_duplicates = [
        {"topic": topic, "chainIds": sorted(chain_ids)}
        for (topic, _), chain_ids in question_groups.items()
        if len(chain_ids) > 1
    ]
    feature_duplicates = [
        {"topic": topic, "chainIds": sorted(chain_ids)}
        for (topic, _), chain_ids in feature_groups.items()
        if len(chain_ids) > 1
    ]

    topics = {
        topic: {
            "chainCount": len(chain_ids),
            "questionContextDuplicateGroups": sum(
                group["topic"] == topic for group in question_duplicates
            ),
            "caseFeatureDuplicateGroups": sum(
                group["topic"] == topic for group in feature_duplicates
            ),
            "manualReviewRequired": True,
        }
        for topic, chain_ids in sorted(topic_chains.items())
    }
    return {
        "schemaVersion": 1,
        "artifactType": "first_aid_candidate_diversity_audit",
        "source": source,
        "chainCount": len(chains),
        "topicCount": len(topics),
        "exactQuestionContextDuplicates": question_duplicates,
        "identicalCaseFeatureDuplicates": feature_duplicates,
        "topics": topics,
        "semanticSimilarity": "not_assessed",
        "manualReviewRequired": True,
        "manualReviewReason": (
            "No calibrated semantic-similarity data is available. Review every topic's "
            "cases for semantic duplicates and clinical relevance before freezing a dataset."
        ),
        "duplicateGroupsRequireHumanResolution": True,
        "releaseEligible": False,
        "reviewedSuccessCountsChanged": False,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact", type=Path, help="JSON artifact containing a chains list")
    parser.add_argument("--report", type=Path, help="Optional JSON report destination")
    args = parser.parse_args()
    try:
        artifact = json.loads(args.artifact.read_text(encoding="utf-8-sig"))
        if not isinstance(artifact, dict):
            raise ValueError("Artifact root must be an object.")
        report = audit_artifact(artifact, str(args.artifact))
    except (OSError, json.JSONDecodeError, ValueError) as error:
        print(f"INVALID: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(rendered, encoding="utf-8")
    else:
        print(rendered, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
