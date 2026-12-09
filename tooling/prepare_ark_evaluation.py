#!/usr/bin/env python3
"""Convert the sourced Markdown chains into the integration test fixture."""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "delivery/s26-ultra/ai-review/ARK-LIBRARY-QUESTION-CHAINS.md"
OUTPUT = ROOT / "integration_test/assets/ark_library_chains.json"

SECTION = re.compile(r"^## (.+?) \(`([^()]+)`\) — 10 chains$")
SCENARIO = re.compile(r"^### ([A-Z_]+-\d{2}) — (.+)$")
QUESTION = re.compile(r"^\*\*Turn (\d) — User:\*\* (.+)$")
SOURCE_LINK = re.compile(r"^\*\*Scenario source:\*\* \[(.+?)\]\((.+?)\)$")


def main() -> None:
    text = SOURCE.read_text(encoding="utf-8-sig")
    scenarios = []
    library = None
    current = None
    for line in text.splitlines():
        section = SECTION.match(line)
        if section:
            library = {"name": section.group(1), "id": section.group(2)}
            continue
        scenario = SCENARIO.match(line)
        if scenario:
            current = {
                "id": scenario.group(1),
                "title": scenario.group(2),
                "library": library,
                "source": None,
                "turns": [],
            }
            scenarios.append(current)
            continue
        if current is None:
            continue
        source = SOURCE_LINK.match(line)
        if source:
            current["source"] = {"title": source.group(1), "url": source.group(2)}
            continue
        question = QUESTION.match(line)
        if question:
            turn = int(question.group(1))
            if turn != len(current["turns"]) + 1:
                raise ValueError(f"{current['id']} has out-of-order turns")
            current["turns"].append(question.group(2))

    if len(scenarios) != 100:
        raise ValueError(f"Expected 100 chains, found {len(scenarios)}")
    if any(not item["library"] or len(item["turns"]) != 4 for item in scenarios):
        raise ValueError("Each chain must have a library and four user turns")
    if any(item["source"] is None for item in scenarios):
        raise ValueError("Each chain must retain its source link")

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(
        json.dumps(scenarios, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Wrote {len(scenarios)} chains and {sum(len(s['turns']) for s in scenarios)} turns to {OUTPUT}")


if __name__ == "__main__":
    main()
