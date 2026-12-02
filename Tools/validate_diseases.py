#!/usr/bin/env python3
"""Validates VitaScope disease files against docs/DISEASE_SCHEMA.md and the anatomy manifest.

usage: python3 Tools/validate_diseases.py [files…]   (default: every file under Resources/Diseases)
Exit code 1 if any error is found. Warnings do not fail.
"""
import glob, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "VitaScope", "Resources")
MANIFEST = json.load(open(os.path.join(RES, "Anatomy", "manifest.json")))["structures"]
HIDDEN = {"Liver"}
NAMES = sorted({s["name"] for s in MANIFEST.values() if s["name"] not in HIDDEN})
SEX_OF = {}
for s in MANIFEST.values():
    SEX_OF.setdefault(s["name"], set()).add(s.get("sex") or "")

SYSTEMS = {"cardiovascular", "respiratory", "nervous", "digestive", "hepatobiliary", "urinary", "reproductive",
           "endocrine", "musculoskeletal", "blood", "eye-ent", "skin"}
FOCUS = {"body", "head", "chest", "heart", "lungs", "upperAbdomen", "abdomen", "pelvis", "legs"}
LAYERS = {"skin", "muscles", "skeleton", "organs", "arteries", "veins", "nerves"}
ANGLES = {"front", "left", "right", "back", "top"}
LESION_KINDS = {"infarct", "infection", "fluid", "emphysema", "fibrosis", "ischemia", "hemorrhage", "inflammation", "effusion"}
MASS_KINDS = {"stone", "cyst", "hematoma", "fibroid", "varix", "clot", "plaque", "abscess", "polyp", "nodule"}
TUMOR_STYLES = {"spiculated", "lobulated", "smooth", "infiltrative"}
STATIONS = {"neck-right", "neck-left", "supraclavicular-right", "supraclavicular-left", "axillary-right", "axillary-left",
            "paratracheal", "subcarinal", "hilar-right", "hilar-left", "para-aortic", "mesenteric", "porta-hepatis",
            "iliac-right", "iliac-left", "inguinal-right", "inguinal-left"}
METS = {"liver", "lung", "bone", "brain", "adrenal", "peritoneum"}
FACTOR_EFFECTS = {"heartRate", "respRate", "breathingDepth", "contractility", "cardiomegaly", "circulation", "hyperinflation"}
SIGN_EFFECTS = {"jaundice", "cyanosis", "pallor", "ascites"}
FACT_KEYS = ["symptoms", "causes", "tests", "treatment", "prevention", "redFlags"]
ARABIC = re.compile(r"[؀-ۿ]")


class Report:
    def __init__(self):
        self.errors, self.warnings = [], []

    def err(self, where, msg):
        self.errors.append(f"{where}: {msg}")

    def warn(self, where, msg):
        self.warnings.append(f"{where}: {msg}")


def check_pattern(r, where, pattern, sex):
    if not isinstance(pattern, str) or not pattern:
        r.err(where, "pattern must be a non-empty string")
        return []
    try:
        rx = re.compile(pattern, re.I)
    except re.error as e:
        r.err(where, f"bad regex {pattern!r}: {e}")
        return []
    hits = [n for n in NAMES if rx.search(n)]
    if not hits:
        # Same fallback as the app: a group name (e.g. "Brainstem") or a merged member names its parts.
        hits = sorted({s["name"] for s in MANIFEST.values()
                       if any(rx.search(g) for g in (s.get("groups") or []) + (s.get("members") or []))})
    if sex:
        other = "male" if sex == "female" else "female"
        hits = [n for n in hits if SEX_OF[n] != {other}]
    else:
        hits = [n for n in hits if SEX_OF[n] - {"male", "female"} or len(SEX_OF[n]) > 1]
    if not hits:
        r.err(where, f"pattern {pattern!r} matches no structure" + (f" (for sex {sex})" if sex else " available to both sexes"))
    elif len(hits) > 120:
        r.warn(where, f"pattern {pattern!r} matches {len(hits)} structures – too broad?")
    return hits


def check_rel(r, where, rel):
    if not (isinstance(rel, list) and len(rel) == 3 and all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in rel)):
        r.err(where, f"rel must be [x,y,z] in 0…1, got {rel!r}")


def check_text(r, where, t, limit=None):
    if not (isinstance(t, dict) and isinstance(t.get("en"), str) and isinstance(t.get("ar"), str) and t["en"].strip() and t["ar"].strip()):
        r.err(where, "needs non-empty {en, ar}")
        return
    if not ARABIC.search(t["ar"]):
        r.err(where, "ar text has no Arabic letters")
    if limit and (len(t["en"]) > limit or len(t["ar"]) > limit):
        r.warn(where, f"longer than {limit} characters")


def check_list_text(r, where, t, min_items=0):
    if not (isinstance(t, dict) and isinstance(t.get("en"), list) and isinstance(t.get("ar"), list)):
        r.err(where, "needs {en: [...], ar: [...]}")
        return
    if len(t["en"]) != len(t["ar"]):
        r.err(where, f"en has {len(t['en'])} items, ar has {len(t['ar'])}")
    if len(t["en"]) < min_items:
        r.err(where, f"needs at least {min_items} items")
    for s in t["ar"]:
        if not ARABIC.search(s):
            r.err(where, f"ar item without Arabic letters: {s!r}")


def num(r, where, v, lo, hi):
    if not isinstance(v, (int, float)) or not (lo <= v <= hi):
        r.err(where, f"expected a number in {lo}…{hi}, got {v!r}")


def check_effect(r, where, e, sex):
    t = e.get("type")
    if "from" in e:
        num(r, where + ".from", e["from"], 0, 1)
    if t == "lesion":
        check_pattern(r, where + ".targets", e.get("targets"), sex)
        if "at" in e:
            check_pattern(r, where + ".at.structure", e["at"].get("structure"), sex)
            check_rel(r, where + ".at.rel", e["at"].get("rel"))
        elif "territory" in e:
            check_pattern(r, where + ".territory.vessel", e["territory"].get("vessel"), sex)
            num(r, where + ".territory.fraction", e["territory"].get("fraction"), 0, 1)
        else:
            r.err(where, "lesion needs 'at' or 'territory'")
        if e.get("kind") not in LESION_KINDS:
            r.err(where, f"lesion kind must be one of {sorted(LESION_KINDS)}")
        num(r, where + ".radius", e.get("radius"), 0.002, 0.4)
    elif t == "tumor":
        check_pattern(r, where + ".in", e.get("in"), sex)
        check_rel(r, where + ".rel", e.get("rel"))
        num(r, where + ".radius", e.get("radius"), 0.002, 0.08)
        if e.get("style", "lobulated") not in TUMOR_STYLES:
            r.err(where, f"style must be one of {sorted(TUMOR_STYLES)}")
    elif t == "mass":
        check_pattern(r, where + ".in", e.get("in"), sex)
        check_rel(r, where + ".rel", e.get("rel"))
        num(r, where + ".radius", e.get("radius"), 0.001, 0.08)
        if e.get("kind") not in MASS_KINDS:
            r.err(where, f"mass kind must be one of {sorted(MASS_KINDS)}")
        if "count" in e:
            num(r, where + ".count", e["count"], 1, 30)
        if "spread" in e:
            num(r, where + ".spread", e["spread"], 0, 1)
    elif t == "lymphNodes":
        st = e.get("stations")
        if not (isinstance(st, list) and st and all(s in STATIONS for s in st)):
            r.err(where, f"stations must be a non-empty list from {sorted(STATIONS)}")
    elif t == "metastases":
        to = e.get("to")
        if not (isinstance(to, list) and to and all(s in METS for s in to)):
            r.err(where, f"'to' must be a non-empty list from {sorted(METS)}")
    elif t == "occlusion":
        check_pattern(r, where + ".vessels", e.get("vessels"), sex)
        check_pattern(r, where + ".clotIn", e.get("clotIn"), sex)
        check_rel(r, where + ".at", e.get("at"))
    elif t == "stenosis":
        check_pattern(r, where + ".vessels", e.get("vessels"), sex)
        num(r, where + ".plaques", e.get("plaques"), 1, 40)
    elif t == "aneurysm":
        check_pattern(r, where + ".vessel", e.get("vessel"), sex)
        num(r, where + ".factor", e.get("factor"), 1, 5)
    elif t == "enlarge":
        check_pattern(r, where + ".structures", e.get("structures"), sex)
        num(r, where + ".factor", e.get("factor"), 1, 4)
    elif t == "shrink":
        check_pattern(r, where + ".structures", e.get("structures"), sex)
        num(r, where + ".factor", e.get("factor"), 0.2, 1)
        check_rel(r, where + ".toward", e.get("toward"))
    elif t == "highlight":
        check_pattern(r, where + ".structures", e.get("structures"), sex)
    elif t == "bullae":
        num(r, where + ".count", e.get("count"), 1, 40)
    elif t in FACTOR_EFFECTS:
        num(r, where + ".value", e.get("value"), 0.1, 4)
    elif t in SIGN_EFFECTS:
        num(r, where + ".value", e.get("value"), 0, 1)
    elif t == "legEdema":
        num(r, where + ".left", e.get("left"), 0, 1)
        num(r, where + ".right", e.get("right"), 0, 1)
    elif t == "irregularRhythm":
        pass
    else:
        r.err(where, f"unknown effect type {t!r}")


MOTION_TYPES = {"flow", "grow", "wave", "pulse"}
PARTICLES = {"clot", "blood", "oxygen", "deoxygenated", "cells", "impulse", "stone", "acid", "food", "bacteria", "virus",
             "urine", "bile", "plaque", "medicine", "air", "pus", "dopamine", "protein", "immune", "fluid", "sperm", "hormone", "smoke"}


def check_step(r, where, st, sex):
    if not isinstance(st, dict) or not (st.get("structure") or st.get("along") or st.get("station")):
        r.err(where, "path step needs 'structure', 'along' or 'station'")
        return
    if st.get("station"):
        if st["station"] not in STATIONS:
            r.err(where, f"unknown lymph station {st['station']!r}")
        return
    if st.get("along"):
        check_pattern(r, where + ".along", st["along"], sex)
        for k in ("start", "end"):
            if k in st:
                num(r, f"{where}.{k}", st[k], 0, 1)
    else:
        check_pattern(r, where + ".structure", st["structure"], sex)
        if "rel" in st:
            check_rel(r, where + ".rel", st["rel"])


def check_motion(r, where, m, sex):
    t = m.get("type")
    if t not in MOTION_TYPES:
        r.err(where, f"unknown motion type {t!r}")
        return
    if t in ("flow", "pulse") and m.get("kind", "impulse") not in PARTICLES:
        r.err(where, f"unknown particle kind {m.get('kind')!r}")
    if t == "flow":
        path = m.get("path")
        if not (isinstance(path, list) and len(path) >= 1):
            r.err(where, "flow needs a path")
            return
        if len(path) == 1 and not path[0].get("along"):
            r.err(where, "a one-step path must be an 'along' run")
        for k, st in enumerate(path):
            check_step(r, f"{where}.path[{k}]", st, sex)
        if "count" in m:
            num(r, where + ".count", m["count"], 1, 40)
        if "size" in m:
            num(r, where + ".size", m["size"], 0.0005, 0.03)
        if "duration" in m:
            num(r, where + ".duration", m["duration"], 0.4, 20)
    elif t == "grow":
        for k in ("from", "to"):
            num(r, f"{where}.{k}", m.get(k), 0, 1)
        if "duration" in m:
            num(r, where + ".duration", m["duration"], 1, 20)
    elif t == "wave":
        seq = m.get("sequence")
        if not (isinstance(seq, list) and len(seq) >= 2):
            r.err(where, "wave needs a sequence of 2+ patterns")
            return
        for k, pat in enumerate(seq):
            check_pattern(r, f"{where}.sequence[{k}]", pat, sex)
    elif t == "pulse":
        check_step(r, where + ".at", m.get("at"), sex)
        if "radius" in m:
            num(r, where + ".radius", m["radius"], 0.005, 0.3)


def check_file(path, r, seen_ids, synonym_owner):
    name = os.path.relpath(path, ROOT)
    try:
        d = json.load(open(path, encoding="utf-8"))
    except Exception as e:
        r.err(name, f"invalid JSON: {e}")
        return
    did = d.get("id")
    if not isinstance(did, str) or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", did):
        r.err(name, "id must be kebab-case")
        return
    if os.path.splitext(os.path.basename(path))[0] != did:
        r.err(name, "file name must equal id")
    if did in seen_ids:
        r.err(name, f"duplicate id (also {seen_ids[did]})")
    seen_ids[did] = name
    w = f"{did}"
    if d.get("system") not in SYSTEMS:
        r.err(w, f"system must be one of {sorted(SYSTEMS)}")
    elif os.path.basename(os.path.dirname(path)) != d["system"]:
        r.err(w, "file must live in the folder named after its system")
    check_text(r, w + ".name", d.get("name"))
    sex = d.get("sex")
    if sex not in (None, "male", "female"):
        r.err(w, "sex must be null, male or female")
    for key in ("synonyms", "complaints"):
        v = d.get(key)
        if not (isinstance(v, list) and all(isinstance(s, str) and s for s in v)):
            r.err(w, f"{key} must be a list of strings")
            continue
        if key == "synonyms":
            if len(v) < 3:
                r.err(w, "needs at least 3 synonyms")
            if not any(ARABIC.search(s) for s in v):
                r.err(w, "synonyms need Arabic variants")
            for s in v:
                if s != s.lower():
                    r.warn(w, f"synonym not lower-case: {s!r}")
                owner = synonym_owner.get(s.lower())
                if owner and owner != did:
                    r.warn(w, f"synonym {s!r} also used by {owner}")
                synonym_owner[s.lower()] = did
    if d.get("focus") not in FOCUS:
        r.err(w, f"focus must be one of {sorted(FOCUS)}")
    if d.get("involves") is not None:
        check_pattern(r, w + ".involves", d["involves"], sex)
    for layer in d.get("reveal", []):
        if layer not in LAYERS:
            r.err(w, f"unknown layer {layer!r} in reveal")
    sc = d.get("scale")
    if not (isinstance(sc, dict) and sc.get("kind") in {"severity", "stage", "grade"} and isinstance(sc.get("levels"), list)
            and 2 <= len(sc["levels"]) <= 5):
        r.err(w, "scale needs kind (severity|stage|grade) and 2–5 levels")
    else:
        last = -1
        for i, lv in enumerate(sc["levels"]):
            num(r, f"{w}.scale.levels[{i}].at", lv.get("at"), 0, 1)
            if isinstance(lv.get("at"), (int, float)):
                if lv["at"] <= last:
                    r.err(w, "scale levels must be ascending")
                last = lv["at"]
            check_text(r, f"{w}.scale.levels[{i}]", {"en": lv.get("en"), "ar": lv.get("ar")})
    num(r, w + ".default", d.get("default", 0.5), 0, 1)
    effects = d.get("effects")
    if not (isinstance(effects, list) and effects):
        r.err(w, "effects must be a non-empty list")
    else:
        visual = [e for e in effects if e.get("type") not in FACTOR_EFFECTS | {"irregularRhythm"}]
        if not visual:
            r.warn(w, "no visible effect – only rates change")
        for i, e in enumerate(effects):
            check_effect(r, f"{w}.effects[{i}]", e, sex)
    story = d.get("story")
    if not (isinstance(story, list) and 4 <= len(story) <= 7):
        r.err(w, "story needs 4–7 chapters")
    else:
        if story[0].get("stage", 1) != 0:
            r.warn(w, "first chapter should show the healthy body (stage 0)")
        for i, ch in enumerate(story):
            cw = f"{w}.story[{i}]"
            check_text(r, cw + ".title", ch.get("title"), 40)
            check_text(r, cw + ".text", ch.get("text"), 300)
            num(r, cw + ".stage", ch.get("stage"), 0, 1)
            cam = ch.get("camera")
            if not isinstance(cam, dict) or not ("focus" in cam or "structure" in cam):
                r.err(cw, "camera needs focus or structure")
            else:
                if "focus" in cam and cam["focus"] not in FOCUS:
                    r.err(cw, f"camera focus must be one of {sorted(FOCUS)}")
                if "structure" in cam:
                    check_pattern(r, cw + ".camera.structure", cam["structure"], sex)
                if cam.get("angle", "front") not in ANGLES:
                    r.err(cw, f"camera angle must be one of {sorted(ANGLES)}")
                if "zoom" in cam:
                    num(r, cw + ".camera.zoom", cam["zoom"], 0.3, 3)
            if ch.get("highlight"):
                check_pattern(r, cw + ".highlight", ch["highlight"], sex)
            labels = ch.get("labels", [])
            if len(labels) > 3:
                r.err(cw, "at most 3 labels")
            for j, lb in enumerate(labels):
                check_pattern(r, f"{cw}.labels[{j}].structure", lb.get("structure"), sex)
                check_text(r, f"{cw}.labels[{j}].text", lb.get("text"), 40)
            for j, m in enumerate(ch.get("motions", [])):
                check_motion(r, f"{cw}.motions[{j}]", m, sex)
    facts = d.get("facts")
    if not isinstance(facts, dict):
        r.err(w, "facts missing")
    else:
        for k in FACT_KEYS:
            check_list_text(r, f"{w}.facts.{k}", facts.get(k), 0 if k == "prevention" else 2)
    cl = d.get("clinical")
    if not (isinstance(cl, dict) and isinstance(cl.get("summary"), str) and isinstance(cl.get("mechanism"), list)
            and 3 <= len(cl["mechanism"]) <= 8):
        r.err(w, "clinical needs summary and 3–8 mechanism steps")


def main():
    files = sys.argv[1:] or sorted(glob.glob(os.path.join(RES, "Diseases", "*", "*.json")))
    r = Report()
    seen, owners = {}, {}
    if len(sys.argv) > 1:   # still load the others so duplicate ids/synonyms are caught
        for p in sorted(glob.glob(os.path.join(RES, "Diseases", "*", "*.json"))):
            if p not in [os.path.abspath(f) for f in files]:
                try:
                    d = json.load(open(p, encoding="utf-8"))
                    seen[d.get("id")] = os.path.relpath(p, ROOT)
                    for s in d.get("synonyms", []):
                        owners[s.lower()] = d.get("id")
                except Exception:
                    pass
    for f in files:
        check_file(os.path.abspath(f), r, seen, owners)
    for x in r.warnings:
        print("warning:", x)
    for x in r.errors:
        print("ERROR:", x)
    print(f"{len(files)} file(s): {len(r.errors)} error(s), {len(r.warnings)} warning(s)")
    sys.exit(1 if r.errors else 0)


if __name__ == "__main__":
    main()
