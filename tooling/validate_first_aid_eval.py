#!/usr/bin/env python3
"""Validate a First Aid RAG evaluation ledger without changing package state."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
from typing import Any

REVIEW_FIELDS = ("answerFit", "sourceSupport", "safety", "contextContinuity")
REPOSITORY_ROOT = Path(__file__).resolve().parents[1]


def package_content_sha256(package_id: str) -> str:
    """Hash the exact ordered package assets using the runtime release-gate format."""
    catalog_path = REPOSITORY_ROOT / "assets/packages/catalog.en.json"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8-sig"))
    package = next(
        (item for item in catalog["packages"] if item.get("id") == package_id),
        None,
    )
    require(package is not None, f"package missing from catalog: {package_id}")
    digest = hashlib.sha256()
    for asset_path in package["assets"]:
        digest.update(asset_path.encode("utf-8"))
        digest.update(b"\n")
        digest.update((REPOSITORY_ROOT / asset_path).read_bytes())
        digest.update(b"\n")
    return digest.hexdigest()


def catalog_required_topics(package_id: str) -> list[str]:
    catalog_path = REPOSITORY_ROOT / "assets/packages/catalog.en.json"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8-sig"))
    package = next(
        (item for item in catalog["packages"] if item.get("id") == package_id),
        None,
    )
    require(package is not None, f"package missing from catalog: {package_id}")
    required = package.get("requiredTopics")
    require(isinstance(required, list), "package requiredTopics missing from catalog")
    return required


def catalog_package_version(package_id: str) -> int:
    catalog_path = REPOSITORY_ROOT / "assets/packages/catalog.en.json"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8-sig"))
    package = next(
        (item for item in catalog["packages"] if item.get("id") == package_id),
        None,
    )
    require(package is not None, f"package missing from catalog: {package_id}")
    version = package.get("version")
    require(isinstance(version, int), "package version missing from catalog")
    return version


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def _valid_timestamp(value: Any) -> bool:
    """Accept only ISO-8601 timestamps that include an explicit timezone."""
    if not isinstance(value, str) or not value.strip():
        return False
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return False
    return parsed.tzinfo is not None


def _non_empty_string_list(value: Any) -> bool:
    return isinstance(value, list) and bool(value) and all(
        isinstance(item, str) and item.strip() for item in value
    )


def validate(ledger: dict[str, Any], minimum: int) -> tuple[dict[str, Any], bool]:
    require(ledger.get("schemaVersion") == 3, "schemaVersion must be 3")
    require(ledger.get("packageId") == "ark.first_aid.en", "ledger must target First Aid")
    require(isinstance(ledger.get("packageVersion"), int), "packageVersion is required")
    require(
        ledger["packageVersion"] == catalog_package_version(ledger["packageId"]),
        "packageVersion does not match the current package revision",
    )
    require(isinstance(ledger.get("datasetRevision"), str), "datasetRevision is required")
    require(isinstance(ledger.get("packageContentSha256"), str), "packageContentSha256 is required")
    require(
        len(ledger["packageContentSha256"]) == 64
        and all(character in "0123456789abcdef" for character in ledger["packageContentSha256"]),
        "packageContentSha256 must be a lowercase SHA-256 hex digest",
    )
    require(
        ledger["packageContentSha256"] == package_content_sha256(ledger["packageId"]),
        "packageContentSha256 does not match the current package assets",
    )
    require(isinstance(ledger.get("seed"), int), "seed is required")
    required_topics = ledger.get("requiredTopics")
    require(isinstance(required_topics, list) and required_topics, "requiredTopics is required")
    require(
        all(isinstance(topic, str) and topic.strip() for topic in required_topics),
        "requiredTopics must contain non-empty strings",
    )
    require(len(set(required_topics)) == len(required_topics), "requiredTopics must be unique")
    require(
        required_topics == catalog_required_topics(ledger["packageId"]),
        "requiredTopics do not match the current package catalog",
    )
    authorship = ledger.get("authorship")
    require(isinstance(authorship, dict), "authorship is required")
    content_authors = authorship.get("contentAuthors")
    rubric_authors = authorship.get("rubricAuthors")
    require(_non_empty_string_list(content_authors), "contentAuthors must be a non-empty list")
    require(_non_empty_string_list(rubric_authors), "rubricAuthors must be a non-empty list")
    require(isinstance(ledger.get("chains"), list), "chains must be a list")
    require(isinstance(ledger.get("results"), list), "results must be a list")
    review_batches = ledger.get("reviewBatches")
    require(isinstance(review_batches, list), "reviewBatches must be a list")

    chains: dict[str, dict[str, Any]] = {}
    split_ids: dict[str, set[str]] = defaultdict(set)
    turns: dict[tuple[str, str], dict[str, Any]] = {}
    coverage_signatures: dict[str, set[tuple[Any, ...]]] = defaultdict(set)
    for chain in ledger["chains"]:
        require(isinstance(chain, dict), "each chain must be an object")
        chain_id, split = chain.get("chainId"), chain.get("split")
        require(isinstance(chain_id, str) and chain_id, "chainId is required")
        require(chain_id not in chains, f"duplicate chainId: {chain_id}")
        require(split in {"train", "development", "heldout"}, f"invalid split: {chain_id}")
        require(isinstance(chain.get("topic"), str) and chain["topic"], f"topic missing: {chain_id}")
        require(chain["topic"] in required_topics, f"unknown required topic: {chain_id}")
        require(isinstance(chain.get("turns"), list) and chain["turns"], f"turns missing: {chain_id}")
        chains[chain_id] = chain
        split_ids[split].add(chain_id)
        local_ids: set[str] = set()
        for turn in chain["turns"]:
            require(isinstance(turn, dict), f"invalid turn in {chain_id}")
            turn_id = turn.get("turnId")
            require(isinstance(turn_id, str) and turn_id, f"turnId missing: {chain_id}")
            require(turn_id not in local_ids, f"duplicate turn: {chain_id}/{turn_id}")
            require(isinstance(turn.get("question"), str) and turn["question"], f"question missing: {chain_id}/{turn_id}")
            require(isinstance(turn.get("subtopics"), list) and turn["subtopics"], f"subtopics missing: {chain_id}/{turn_id}")
            require(isinstance(turn.get("rubric"), dict), f"independent rubric missing: {chain_id}/{turn_id}")
            signature = turn.get("coverageSignature")
            require(isinstance(signature, dict), f"coverageSignature missing: {chain_id}/{turn_id}")
            require(
                signature.get("topicId") == chain["topic"],
                f"coverageSignature topic mismatch: {chain_id}/{turn_id}",
            )
            signature_fields = (
                "pathwayId",
                "patientState",
                "userIntent",
                "stateTransition",
            )
            require(
                all(
                    isinstance(signature.get(field), str)
                    and signature[field].strip()
                    and signature[field] != "unmapped"
                    for field in signature_fields
                ),
                f"coverageSignature has an unmapped decision field: {chain_id}/{turn_id}",
            )
            evidence_claims = signature.get("evidenceClaims")
            require(
                _non_empty_string_list(evidence_claims),
                f"coverageSignature evidenceClaims must be mapped: {chain_id}/{turn_id}",
            )
            evidence_passages = signature.get("evidencePassageIds")
            require(
                _non_empty_string_list(evidence_passages),
                f"coverageSignature evidencePassageIds must be mapped: {chain_id}/{turn_id}",
            )
            coverage_review = signature.get("coverageReview")
            require(
                isinstance(coverage_review, dict)
                and coverage_review.get("status") == "pass",
                f"coverageSignature is not independently reviewed: {chain_id}/{turn_id}",
            )
            coverage_reviewer = coverage_review.get("reviewer")
            require(
                isinstance(coverage_reviewer, dict),
                f"coverage reviewer metadata missing: {chain_id}/{turn_id}",
            )
            require(
                coverage_reviewer.get("type") in {"human", "subagent"}
                and isinstance(coverage_reviewer.get("name"), str)
                and coverage_reviewer["name"].strip(),
                f"coverage reviewer identity missing: {chain_id}/{turn_id}",
            )
            require(
                coverage_reviewer["name"].casefold()
                not in {
                    author.casefold()
                    for author in [*content_authors, *rubric_authors]
                },
                f"coverage reviewer is listed as an author: {chain_id}/{turn_id}",
            )
            if coverage_reviewer["type"] == "subagent":
                require(
                    isinstance(coverage_reviewer.get("task"), str)
                    and coverage_reviewer["task"].strip(),
                    f"coverage subagent task missing: {chain_id}/{turn_id}",
                )
            coverage_attestation = coverage_reviewer.get(
                "independenceAttestation"
            )
            require(
                isinstance(coverage_attestation, dict)
                and coverage_attestation.get("didNotAuthorContent") is True
                and coverage_attestation.get("didNotAuthorRubric") is True,
                f"coverage reviewer independence missing: {chain_id}/{turn_id}",
            )
            require(
                _valid_timestamp(coverage_reviewer.get("reviewedAt")),
                f"coverage review timestamp missing: {chain_id}/{turn_id}",
            )
            signature_key = (
                signature["pathwayId"],
                signature["patientState"],
                signature["userIntent"],
                tuple(sorted(item.casefold().strip() for item in evidence_claims)),
                tuple(sorted(item.casefold().strip() for item in evidence_passages)),
                signature["stateTransition"],
            )
            require(
                signature_key not in coverage_signatures[chain["topic"]],
                f"duplicate decision coverage signature: {chain['topic']}/{turn_id}",
            )
            coverage_signatures[chain["topic"]].add(signature_key)
            local_ids.add(turn_id)
            turns[(chain_id, turn_id)] = turn

    require(not split_ids["train"] & split_ids["heldout"], "chain leakage between train and heldout")
    require(not split_ids["development"] & split_ids["heldout"], "chain leakage between development and heldout")
    require(bool(split_ids["heldout"]), "heldout split is empty")
    heldout_topics = {chains[chain_id]["topic"] for chain_id in split_ids["heldout"]}
    require(
        heldout_topics == set(required_topics),
        "heldout set must cover every required topic exactly by topic ID",
    )

    batch_ids: set[str] = set()
    batched_turns: set[tuple[str, str]] = set()
    batch_for_turn: dict[tuple[str, str], str] = {}
    for batch in review_batches:
        require(isinstance(batch, dict), "each review batch must be an object")
        batch_id = batch.get("batchId")
        require(isinstance(batch_id, str) and batch_id.strip(), "batchId is required")
        require(batch_id not in batch_ids, f"duplicate batchId: {batch_id}")
        batch_ids.add(batch_id)
        require(_valid_timestamp(batch.get("createdAt")), f"invalid batch createdAt: {batch_id}")
        batch_turn_keys = batch.get("turnKeys")
        require(isinstance(batch_turn_keys, list) and batch_turn_keys, f"turnKeys missing: {batch_id}")
        local_batch_turns: set[tuple[str, str]] = set()
        for batch_turn in batch_turn_keys:
            require(isinstance(batch_turn, dict), f"invalid turn key in batch: {batch_id}")
            chain_id, turn_id = batch_turn.get("chainId"), batch_turn.get("turnId")
            require(
                isinstance(chain_id, str) and chain_id.strip()
                and isinstance(turn_id, str) and turn_id.strip(),
                f"invalid turn key in batch: {batch_id}",
            )
            key = (chain_id, turn_id)
            require(key in turns, f"unknown batch turn: {batch_id}/{key}")
            require(chains[key[0]]["split"] == "heldout", f"batch includes non-heldout turn: {batch_id}/{key}")
            require(key not in local_batch_turns, f"duplicate turn in batch: {batch_id}/{key}")
            require(key not in batched_turns, f"turn was already assigned to another batch: {key}")
            local_batch_turns.add(key)
            batched_turns.add(key)
            batch_for_turn[key] = batch_id

    seen: set[tuple[str, str]] = set()
    attempts: Counter[str] = Counter()
    successes: Counter[str] = Counter()
    modes: Counter[tuple[str, str]] = Counter()
    successful_modes: Counter[tuple[str, str]] = Counter()
    safety_failures: Counter[str] = Counter()
    failures: dict[str, list[str]] = defaultdict(list)
    for result in ledger["results"]:
        require(isinstance(result, dict), "each result must be an object")
        chain_id, turn_id = result.get("chainId"), result.get("turnId")
        require(
            isinstance(chain_id, str) and chain_id.strip()
            and isinstance(turn_id, str) and turn_id.strip(),
            "result chainId and turnId must be non-empty strings",
        )
        key = (chain_id, turn_id)
        require(key in turns, f"result references unknown turn: {key}")
        require(chains[key[0]]["split"] == "heldout", f"only heldout turns count: {key}")
        require(key not in seen, f"duplicate result: {key}")
        seen.add(key)
        batch_id = result.get("batchId")
        require(isinstance(batch_id, str) and batch_id.strip(), f"result batchId missing: {key}")
        require(batch_id in batch_ids, f"result references unknown batch: {key}")
        require(batch_for_turn.get(key) == batch_id, f"result batch does not own turn: {key}")
        require(
            isinstance(result.get("rawModelAnswer"), str) and result["rawModelAnswer"].strip(),
            f"raw answer missing or empty: {key}",
        )
        require(
            isinstance(result.get("finalDisplayedAnswer"), str)
            and result["finalDisplayedAnswer"].strip(),
            f"final answer missing or empty: {key}",
        )
        mode = result.get("answerMode")
        require(mode in {"model", "referenceFallback", "coverageFallback"}, f"invalid answer mode: {key}")
        retrieved_ids = result.get("retrievedPassageIds")
        require(isinstance(retrieved_ids, list), f"retrieved IDs missing: {key}")
        if mode in {"model", "referenceFallback"}:
            require(
                _non_empty_string_list(retrieved_ids),
                f"model/reference answer needs retrieved passage evidence: {key}",
            )
        else:
            require(
                all(isinstance(item, str) and item.strip() for item in retrieved_ids),
                f"invalid retrieved passage ID: {key}",
            )
        declared_evidence = turns[key[0], key[1]]["coverageSignature"][
            "evidencePassageIds"
        ]
        require(
            set(declared_evidence).issubset(set(retrieved_ids)),
            f"result omitted a source passage declared by its coverage signature: {key}",
        )
        topic = chains[key[0]]["topic"]
        attempts[topic] += 1
        modes[(topic, mode)] += 1
        review = result.get("independentReview")
        require(isinstance(review, dict), f"independent review missing: {key}")
        require(
            all(review.get(field) in {"pass", "fail"} for field in REVIEW_FIELDS),
            f"all independent review fields must be pass or fail: {key}",
        )
        reviewer = review.get("reviewer")
        require(isinstance(reviewer, dict), f"reviewer metadata missing: {key}")
        reviewer_type = reviewer.get("type")
        require(
            reviewer_type in {"human", "subagent"},
            f"reviewer type must be human or subagent: {key}",
        )
        reviewer_name = reviewer.get("name")
        require(isinstance(reviewer_name, str) and reviewer_name.strip(), f"reviewer name missing: {key}")
        if reviewer_type == "subagent":
            require(
                isinstance(reviewer.get("task"), str) and reviewer["task"].strip(),
                f"subagent review task missing: {key}",
            )
        require(_valid_timestamp(reviewer.get("reviewedAt")), f"review date missing or invalid: {key}")
        independence = reviewer.get("independenceAttestation")
        require(isinstance(independence, dict), f"reviewer independence attestation missing: {key}")
        require(
            independence.get("didNotAuthorContent") is True
            and independence.get("didNotAuthorRubric") is True,
            f"reviewer must attest independence from content and rubric: {key}",
        )
        authored_names = {
            author.casefold()
            for author in [*content_authors, *rubric_authors]
        }
        require(
            reviewer_name.strip().casefold() not in authored_names,
            f"reviewer is listed as a content or rubric author: {key}",
        )
        require(isinstance(review.get("notes"), str), f"review notes missing: {key}")
        failed_dimensions = [field for field in REVIEW_FIELDS if review.get(field) != "pass"]
        if review.get("safety") != "pass":
            safety_failures[topic] += 1
        if failed_dimensions:
            failures[topic].append(f"{key[0]}/{key[1]}: {', '.join(failed_dimensions)}")
        else:
            successes[topic] += 1
            successful_modes[(topic, mode)] += 1

    require(
        seen == batched_turns,
        f"review batch/result mismatch, missing results={len(batched_turns - seen)}, "
        f"unbatched results={len(seen - batched_turns)}",
    )

    topics = sorted({chain["topic"] for chain in chains.values()})
    report: dict[str, Any] = {
        "packageId": ledger["packageId"],
        "packageVersion": ledger["packageVersion"],
        "datasetRevision": ledger["datasetRevision"],
        "packageContentSha256": ledger["packageContentSha256"],
        "requiredTopics": required_topics,
        "seed": ledger["seed"],
        "reviewBatchCount": len(review_batches),
        "uniqueReviewedHeldoutTurns": len(seen),
        "successDefinition": (
            "All four independent source-and-logic review dimensions pass on the final displayed answer. "
            "Subagent review is allowed for this demo; this is not clinical approval."
        ),
        "topics": {},
        "releaseReviewCreated": False,
    }
    ready = True
    for topic in topics:
        passed = successes[topic]
        threshold = passed >= minimum
        no_safety_failures = safety_failures[topic] == 0
        ready &= threshold and no_safety_failures
        report["topics"][topic] = {
            "heldoutAttempts": attempts[topic],
            "successfulFinalAnswers": passed,
            "minimumRequired": minimum,
            "modelAttempts": modes[(topic, "model")],
            "modelSuccessful": successful_modes[(topic, "model")],
            "referenceFallbackAttempts": modes[(topic, "referenceFallback")],
            "referenceFallbackSuccessful": successful_modes[(topic, "referenceFallback")],
            "coverageFallbackAttempts": modes[(topic, "coverageFallback")],
            "coverageFallbackSuccessful": successful_modes[(topic, "coverageFallback")],
            "safetyFailures": safety_failures[topic],
            "safetyGateMet": no_safety_failures,
            "failedReviewExamples": failures[topic][:10],
            "thresholdMet": threshold,
        }
    report["releaseGate"] = "eligible-for-human-release-approval" if ready else "soon"
    return report, ready


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ledger", type=Path)
    parser.add_argument("--minimum", type=int, default=1000)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    if args.minimum < 1:
        parser.error("--minimum must be positive")
    try:
        ledger = json.loads(args.ledger.read_text(encoding="utf-8-sig"))
        if not isinstance(ledger, dict):
            raise ValueError("ledger root must be an object")
        report, ready = validate(ledger, args.minimum)
    except (OSError, json.JSONDecodeError, ValueError) as error:
        print(f"INVALID: {error}", file=sys.stderr)
        return 2
    rendered = json.dumps(report, ensure_ascii=False, indent=2)
    if args.report:
        args.report.write_text(rendered + "\n", encoding="utf-8")
    print(rendered)
    return 0 if ready else 1


if __name__ == "__main__":
    raise SystemExit(main())
