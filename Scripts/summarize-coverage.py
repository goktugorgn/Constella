"""Write a Markdown line coverage summary for the package's production sources."""

import json
import sys
from collections import defaultdict
from pathlib import Path


source_root = Path(__file__).resolve().parents[1] / "Sources"
report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
totals = defaultdict(lambda: [0, 0])
for mapping in report["data"]:
    for source in mapping["files"]:
        path = Path(source["filename"]).resolve()
        if not path.is_relative_to(source_root):
            continue
        target = path.relative_to(source_root).parts[0]
        lines = source["summary"]["lines"]
        totals[target][0] += lines["covered"]
        totals[target][1] += lines["count"]

if not totals:
    sys.exit("No production source files found in the SwiftPM coverage report.")

print("### Line coverage\n")
print("| Target | Covered lines | Coverage |")
print("| --- | ---: | ---: |")
for target, (covered, count) in sorted(totals.items()):
    print(f"| {target} | {covered}/{count} | {covered / count:.1%} |" if count else f"| {target} | 0/0 | — |")
covered = sum(target[0] for target in totals.values())
count = sum(target[1] for target in totals.values())
print(f"| **Total** | **{covered}/{count}** | **{covered / count:.1%}** |")
