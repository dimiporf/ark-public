"""Merge clinically unreviewed First Aid proposals into the demo-only pack."""

import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DRAFT_PATH = ROOT / "delivery/s26-ultra/ai-review/ARK-FIRST-AID-PASSAGE-DRAFT-v1.json"
PACK_PATH = ROOT / "assets/modules/first_aid.en.json"
CATALOG_PATH = ROOT / "assets/packages/catalog.en.json"


def main() -> None:
    draft = json.loads(DRAFT_PATH.read_text(encoding="utf-8"))
    pack = json.loads(PACK_PATH.read_text(encoding="utf-8"))
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    catalog_entry = next(
        item for item in catalog["packages"] if item["id"] == "ark.first_aid.en"
    )

    proposals = (
        draft["proposedPassages"]
        + draft["additionalProposedPassages"]
        + draft["additionalPriorityPassages"]
    )
    current_ids = {passage["id"] for passage in pack["passages"]}
    proposal_ids = [passage["id"] for passage in proposals]
    if pack["version"] != 1 or catalog_entry["version"] != 1:
        raise SystemExit("Expected the untouched First Aid v1 demo pack.")
    if len(set(proposal_ids)) != len(proposal_ids) or current_ids.intersection(proposal_ids):
        raise SystemExit("Draft passage IDs must be unique and new to the package.")

    taxonomy = draft["stableTopicTaxonomy"]
    topic_ids = taxonomy["existingPassageTopics"] + taxonomy["proposedPassageTopics"]
    if len(topic_ids) != 41 or len(set(topic_ids)) != 41:
        raise SystemExit("Expected 41 unique First Aid evaluation topic IDs.")
    if set(current_ids) != set(taxonomy["existingPassageTopics"]):
        raise SystemExit("Draft taxonomy no longer matches existing passage IDs.")
    if set(proposal_ids) != set(taxonomy["proposedPassageTopics"]):
        raise SystemExit("Draft passage IDs no longer match the proposed taxonomy.")

    merged = []
    for passage in proposals:
        required = (
            "id",
            "title",
            "terms",
            "text",
            "source",
            "sourceUrl",
            "sourceJurisdiction",
            "reviewedAt",
        )
        if any(not passage.get(field) for field in required):
            raise SystemExit(f"Draft passage lacks required metadata: {passage.get('id')}")
        merged.append(
            {
                "id": passage["id"],
                "topicId": passage["id"],
                "title": passage["title"],
                "terms": passage["terms"],
                "text": passage["text"],
                "source": passage["source"],
                "url": passage["sourceUrl"],
                "reviewedAt": passage["reviewedAt"],
                "jurisdiction": passage["sourceJurisdiction"],
                "risk": "emergency",
                "additionalSources": passage.get("additionalSources", []),
                "sourceEvidence": passage.get("evidence", ""),
                "clinicalReviewStatus": "unreviewed_demo",
            }
        )

    for passage in pack["passages"]:
        passage["topicId"] = passage["id"]
    pack["passages"].extend(merged)
    pack["version"] = 2
    pack["clinicalReviewStatus"] = "unreviewed_demo"
    pack["clinicalReviewNotice"] = (
        "Demo educational content only; not clinically reviewed."
    )
    catalog_entry["version"] = 2
    catalog_entry["requiredTopics"] = topic_ids
    catalog_entry.pop("releaseReview", None)

    PACK_PATH.write_text(
        json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    CATALOG_PATH.write_text(
        json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Merged {len(merged)} unreviewed demo passages; {len(topic_ids)} topics required.")
    print("The package remains unreleased until every topic passes review and approval.")


if __name__ == "__main__":
    main()
