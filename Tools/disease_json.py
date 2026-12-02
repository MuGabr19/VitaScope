"""Read/write disease files in the repo's compact JSON style.

Small objects and lists stay on one line; larger ones are expanded, so files stay readable and diffs small.

    from disease_json import load, save
    d = load("nervous/ischaemic-stroke")
    d["story"][1]["motions"] = [...]
    save(d)
"""
import json
import os

ROOT = os.path.join(os.path.dirname(__file__), "..", "VitaScope", "Resources", "Diseases")
WIDTH = 150


def path_of(ref):
    return ref if ref.endswith(".json") else os.path.join(ROOT, ref + ".json")


def load(ref):
    with open(path_of(ref), encoding="utf-8") as f:
        d = json.load(f)
    d["__path"] = path_of(ref)
    return d


def dumps(v, indent=0):
    flat = json.dumps(v, ensure_ascii=False, separators=(", ", ": "))
    if isinstance(v, dict):
        flat = flat.replace("{", "{ ", 1)[:-1] + " }" if v else "{}"
    if not isinstance(v, (dict, list)) or len(flat) + indent <= WIDTH:
        return flat
    pad = " " * (indent + 2)
    if isinstance(v, list) and all(not isinstance(x, (dict, list)) for x in v):
        # Word-wrap long lists of strings/numbers instead of one item per line.
        lines, line = [], ""
        for x in v:
            item = json.dumps(x, ensure_ascii=False)
            if line and len(pad) + len(line) + len(item) + 2 > WIDTH:
                lines.append(line.rstrip())
                line = ""
            line += item + ", "
        lines.append(line[:-2])
        return "[\n" + ",\n".join(pad + l.rstrip(",") for l in lines) + "\n" + " " * indent + "]"
    if isinstance(v, list):
        items = [pad + dumps(x, indent + 2) for x in v]
        return "[\n" + ",\n".join(items) + "\n" + " " * indent + "]"
    items = [pad + json.dumps(k, ensure_ascii=False) + ": " + dumps(x, indent + 2) for k, x in v.items()]
    return "{\n" + ",\n".join(items) + "\n" + " " * indent + "}"


def save(d, ref=None):
    path = path_of(ref) if ref else d.pop("__path")
    d.pop("__path", None)
    with open(path, "w", encoding="utf-8") as f:
        f.write(dumps(d) + "\n")
