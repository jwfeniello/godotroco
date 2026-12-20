"""Writes reference/objects/outlines.gd from section 18 of docs/OBJECTS_SPEC.md."""
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent
text = (root / "docs/OBJECTS_SPEC.md").read_text(encoding="utf8").split("\n## 18.")[1]
out = [
    "class_name Outlines",
    "extends RefCounted",
    "## Solid outlines of characters, made by tools/make_outlines.py from OBJECTS_SPEC 18. Do not edit by hand.",
    "## Corners are in units with y up. Edges are pairs of corner numbers in file order, which decides the order of contact.",
    "",
    "const ALL := {",
]
for title, corners, edges in re.findall(r"\*\*([^*]+)\*\*[^\n]*\n- Corners: ([^\n]*)\n- Edges: ([^\n]*)", text):
    key = re.sub(r"[^a-z]+", "_", re.split(r" (?:at|shut|before)\b", title.lower())[0].strip()).strip("_")
    points = re.findall(r"(\d+) \((-?[\d.]+), (-?[\d.]+)\)", corners)
    assert [int(p[0]) for p in points] == list(range(len(points))), title
    pairs = re.findall(r"(\d+)-(\d+)", edges)
    assert all(int(a) < len(points) and int(b) < len(points) for a, b in pairs), title
    out.append('\t"%s": {\n\t\tcorners = [%s],\n\t\tedges = [%s]},' % (
        key, ", ".join("%s, %s" % p[1:] for p in points), ", ".join("%s, %s" % p for p in pairs)))
out.append("}\n")
(root / "reference/objects/outlines.gd").write_text("\n".join(out), encoding="utf8", newline="\n")
print("\n".join(re.findall(r'^\t"(.*?)"', "\n".join(out), re.M)))
