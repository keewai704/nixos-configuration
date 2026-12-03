#!/usr/bin/env python3
import json, sys

if len(sys.argv) != 2:
    raise SystemExit("usage: clamp-figma-gaps.py <tree.json>")
p = sys.argv[1]
d = json.load(open(p))
fixes = {"itemSpacing": 0, "paddingLeft": 0, "paddingRight": 0, "paddingTop": 0, "paddingBottom": 0}
count = 0
def walk(n):
    global count
    for k in list(fixes):
        if k in n and isinstance(n[k], (int, float)) and n[k] < 0:
            n[k] = 0
            count += 1
    for c in n.get("children") or []:
        walk(c)
for c in d.get("document", {}).get("children") or []:
    walk(c)
json.dump(d, open(p, "w"))
print("negative gaps/paddings clamped:", count)
