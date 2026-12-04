"""
VitaScope anatomy asset pipeline.

Converts the Z-Anatomy system FBX files into per-layer USDZ files that
RealityKit loads directly, plus a JSON manifest describing every structure
(display name, layer, tissue, motion group, bounds).

Run with Blender's Python module (pip install bpy usd-core, Python 3.11):

    python build_anatomy.py --src <folder with FBX files> --out <Resources/Anatomy> [--dry-run]

Coordinate system of the output: metres, Y up, the body faces +Z,
+X is the patient's LEFT side, feet at y = 0.
"""
import argparse
import collections
import json
import math
import os
import re
import sys

import bpy
import numpy as np

# ----------------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------------

# "classic": the original reduced Z-Anatomy exports. "hires": the full-resolution exports from
# github.com/LluisV/Z-Anatomy (Resources/Models/FBX, CC BY-SA 4.0), decimated only where the detail is not
# visible on a phone. Ratios can be overridden with --ratio system=value.
PROFILES = {
    "classic": {
        "BodyRegions100.fbx":         {"system": "skin",     "decimate": 0.55},
        "MuscularSystem30.fbx":       {"system": "muscles",  "decimate": 0.30},
        "SkeletalSystem30.fbx":       {"system": "skeleton", "decimate": 0.65},
        "VisceralSystem25.fbx":       {"system": "visceral", "decimate": 0.90},
        "CardiovascularSystem22.fbx": {"system": "vessels",  "decimate": 0.38},
        "NervousSystem22-55.fbx":     {"system": "nervous",  "decimate": 0.32},
    },
    "hires": {
        "SkeletalSystem100.fbx":      {"system": "skeleton", "decimate": 1.0},
        "Joints100.fbx":              {"system": "joints",   "decimate": 1.0},
        "MuscularSystem100.fbx":      {"system": "muscles",  "decimate": 1.0},
        "VisceralSystem100.fbx":      {"system": "visceral", "decimate": 1.0},
        "CardioVascular41.fbx":       {"system": "vessels",  "decimate": 1.0},
        "NervousSystem100.fbx":       {"system": "nervous",  "decimate": 1.0},
    },
}
SOURCES = PROFILES["classic"]
START_ID = 0
KEEP_MANIFEST = None
KEEP_LAYERS = set()
CARRY = set()
LOD = 1.0
NO_LOD = set()

# Objects smaller than this (triangles, before decimation) are merged with
# their siblings unless they match KEEP_SEPARATE.
MERGE_BELOW = 2500
# Never decimate below this many triangles.
MIN_TRIS = 160

KEEP_SEPARATE = re.compile(
    r"(ventricle$|atrium|auricle|coronary|interventricular|circumflex|aorta|vena cava|pulmonary trunk|"
    r"lobe of (right|left) lung|^trachea$|main bronchus|^liver$|segment of liver|kidney|spleen|stomach|pancreas|"
    r"gallbladder|urinary bladder|^diaphragm$|heart|appendix|ureter|caecum|cecum|esophagus|oesophagus|duodenum|"
    r"thyroid|suprarenal|adrenal|bronchus|leaflet|carotid|jugular|femoral|subclavian|iliac|renal|"
    r"cerebell|frontal lobe|parietal lobe|occipital lobe|temporal lobe|brainstem|spinal cord|"
    r"sciatic|vagus|median nerve|ulnar nerve|radial nerve|femoral nerve|"
    r"skull|mandible|sternum|rib|vertebra|humerus|femur|tibia|fibula|radius|ulna|clavicle|scapula|hip bone|sacrum|"
    r"scaphoid|lunate|triquetr|pisiform|trapezium|trapezoid|capitate|hamate|metacarpal|phalanx|"
    r"internal thoracic|intercostal|pericardiacophrenic|musculophrenic|epigastric|"
    r"pectoralis|deltoid|rectus abdominis|biceps|triceps|quadriceps|rectus femoris|vastus|gastrocnemius|"
    r"gluteus|latissimus|trapezius|sternocleidomastoid|external oblique|soleus|sartorius)",
    re.I,
)

# Structures replaced by the female model (Tools/build_female.py) for female patients.
MALE_ONLY = re.compile(
    r"^(penis|male internal genitalia|male external genitalia|male genital|prostate|testis|scrotum|"
    r"dorsal (artery|vein|nerve)s? of penis|deep (artery|vein)s? of penis|hip bone|sacrum|coccyx|skin)",
    re.I,
)

# Annotation geometry in the full-resolution exports: landmark patches and label markers drawn on top of
# the real surfaces (".s", ".t", ".i", ".j"), and muscle origin/insertion areas (".ol", ".or", ".el", ".er").
DROP_NAME = re.compile(r"(-line$|-curve|\.g$|^text|^\?|^\[|reference|plane$|\.(s|t|i|j|el|er|ol|or)$|\.[oei]\d+[lr]?$)", re.I)
DROP_MATERIAL = {"Text", "Black", "Material", "Suture", "Teeth-roots", "Articular capsule"}

# ----------------------------------------------------------------------------
# Classification
# ----------------------------------------------------------------------------


def referenced_names(diseases_dir):
    """Exact structure names the condition files point at (patterns like ^Name$ or ^A$|^B$)."""
    names = set()

    def add(pattern):
        for alt in pattern.split("|"):
            alt = alt.strip()
            if not (alt.startswith("^") and alt.endswith("$")):
                continue
            body = alt[1:-1]
            plain = body.replace("\\(", "(").replace("\\)", ")").replace("\\.", ".")
            # Only literal names (sides in brackets are fine); skip real regular expressions.
            if re.search(r"[\[\]*+?{}\\]", plain) or re.search(r"\((?!left\)|right\))", plain):
                continue
            names.add(plain.lower())

    def walk(x):
        if isinstance(x, dict):
            for v in x.values():
                walk(v)
        elif isinstance(x, list):
            for v in x:
                walk(v)
        elif isinstance(x, str) and "^" in x:
            add(x)

    for root, _, files in os.walk(diseases_dir):
        for f in files:
            if f.endswith(".json"):
                with open(os.path.join(root, f)) as fh:
                    walk(json.load(fh))
    return names


REFERENCED = set()


def ancestors(obj):
    p = obj.parent
    while p is not None:
        yield p.name
        p = p.parent


def classify(system, name, material, chain):
    """Returns (layer, tissue) or None to drop the object."""
    n = name.lower()
    chain_l = " / ".join(chain).lower()

    if system == "skin":
        return ("skin", "skin")

    if system == "muscles":
        if n.startswith("diaphragm") and "fascia" not in n:
            return ("muscles", "diaphragm")
        if material == "Fascia" or "fascia" in n or "septum" in n or "aponeuros" in n and "abdomin" not in n:
            return None  # fascial sheets hide the muscles they wrap
        if material == "Tendon":
            return ("muscles", "tendon")
        return ("muscles", "muscle")

    if system == "joints":
        # Articular cartilage, menisci, discs and ligaments that hold the skeleton together.
        if material in ("Cartilage",) or re.search(r"cartilage|menisc|disc|labrum", n):
            return ("skeleton", "cartilage")
        if material in ("Ligament", "Tendon") or "ligament" in n or "membrane" in n:
            return ("skeleton", "tendon")
        return None

    if system == "skeleton":
        if material == "Cartilage":
            return ("skeleton", "cartilage")
        if material in ("Teeth", "Dentine"):
            return ("skeleton", "tooth")
        return ("skeleton", "bone")

    if system == "vessels":
        in_heart = "heart.g" in chain_l or "valve" in chain_l or "valve" in n
        if material != "Vein" and ("arteries of heart" in chain_l or "coronary artery" in n
                                    or "interventricular artery" in n or n == "circumflex artery of heart"):
            return ("arteries", "coronary")
        if "cardiac veins" in chain_l or "coronary sinus" in chain_l or n == "coronary sinus":
            return ("veins", "vein")
        if in_heart:
            if "atrium" in n or "auricle" in n:
                return ("organs", "atrium")
            if material in ("Cartilage", "Ligament") or "leaflet" in n or "cusp" in n or "chord" in n:
                return ("organs", "valve")
            return ("organs", "heartMuscle")
        if material == "Pulmonary artery":
            return ("arteries", "pulmonaryArtery")
        if material == "Pulmonary vein":
            return ("veins", "pulmonaryVein")
        if material == "Artery":
            return ("arteries", "artery")
        if material == "Vein":
            return ("veins", "vein")
        return None

    if system == "visceral":
        if material == "Ligament" and n != "liver":
            return None
        if n == "liver" or "of liver" in n:
            return ("organs", "liver")
        if "lobe of" in n and "lung" in n:
            return ("organs", "lung")
        if "bronch" in n or "trachea" in n or "larynx" in chain_l or "bronchi" == material.lower():
            return ("organs", "airway")
        if "kidney" in n or "ureter" in n or "renal" in n:
            return ("organs", "kidney")
        if "spleen" in n:
            return ("organs", "spleen")
        if "pancrea" in n:
            return ("organs", "pancreas")
        if "bladder" in n and "gall" not in n:
            return ("organs", "bladder")
        if "gallbladder" in n or "bile" in n or "cystic duct" in n:
            return ("organs", "gallbladder")
        if "stomach" in n:
            return ("organs", "stomach")
        if re.search(r"intestin|colon|duoden|jejun|ileum|cecum|caecum|rectum|appendix|sigmoid|taenia|esophag|oesophag|pharyn|anal", n + " " + chain_l):
            return ("organs", "intestine")
        if re.search(r"thyroid|thymus|gland|adrenal|suprarenal|prostat|testis|ovary|uterus|hypophys|pineal", n + " " + chain_l):
            return ("organs", "gland")
        if material in ("Mucosa", "Organ", "Intestine", "Lung", "Gland", "Ductus"):
            return ("organs", "organ")
        return None

    if system == "nervous":
        if material in ("Bone", "Ligament", "Cartilage", "Artery", "Muscular origin", "Trapezius", "Fascia", "Mucosa"):
            return None
        if material == "LCR":
            return ("nerves", "csf")
        if material in ("Cornea", "Eye", "Iris") or "eyeball" in chain_l or "lens" in n:
            return ("nerves", "eye")
        if material == "Nerve" or "nerve" in n or "plexus" in chain_l:
            return ("nerves", "nerve")
        return ("nerves", "brain")

    return None


def motion_for(layer, tissue, name, chain):
    n = name.lower()
    chain_l = " / ".join(chain).lower()
    if tissue in ("heartMuscle", "valve", "coronary") or (layer == "veins" and ("cardiac veins" in chain_l or "coronary sinus" in chain_l)):
        return "heart"
    if tissue == "atrium":
        return "atria"
    # Everything inside a lung (lobes, lobar and segmental bronchi and vessels) breathes with it; only the
    # trachea, main bronchi and the pulmonary trunk and hilar vessels stay put.
    inside_lung = re.search(r"lobe|lobar|segment|lingul", n)
    if tissue == "lung" or (tissue in ("airway", "pulmonaryArtery", "pulmonaryVein") and inside_lung):
        if "right lung" in n or "right lung" in chain_l:
            return "lungR"
        if "left lung" in n or "left lung" in chain_l:
            return "lungL"
    if tissue == "diaphragm":
        return "diaphragm"
    if layer == "skeleton" and re.search(r"\brib\b|ribs|sternum|manubrium|xiphoid|costal", n + " " + chain_l):
        return "chest"
    if layer == "skin" and re.search(r"pectoral|mammary|sternal|thorac|axillar|scapular|costal|hypochond|epigastr|breast|infraclavic", n):
        return "chestSkin"
    return ""


def display_name(name):
    side = ""
    base = name
    m = re.search(r"\.(l|r)$", base)
    if m:
        side = " (left)" if m.group(1) == "l" else " (right)"
        base = base[: -2]
    base = re.sub(r"\.\d{3}$", "", base)
    base = re.sub(r"\.g$", "", base)
    base = base.strip()
    if base.startswith("(") and base.endswith(")"):
        base = base[1:-1]
    base = base.strip("[] ")
    return (base[:1].upper() + base[1:] + side).strip()


# ----------------------------------------------------------------------------
# Geometry extraction
# ----------------------------------------------------------------------------

# Z-up (Blender) -> Y-up (RealityKit):  (x, y, z) -> (x, z, -y)
AXIS = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=np.float64)


def extract(obj, ratio, depsgraph):
    tris_raw = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris_raw <= 0:
        return None
    mod = None
    if ratio < 0.999 and tris_raw * ratio >= MIN_TRIS:
        mod = obj.modifiers.new("vs_decimate", "DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
    depsgraph.update()
    ev = obj.evaluated_get(depsgraph)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    nv = len(me.vertices)
    nt = len(me.loop_triangles)
    if nv == 0 or nt == 0:
        ev.to_mesh_clear()
        if mod:
            obj.modifiers.remove(mod)
        return None
    co = np.empty(nv * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    nrm = np.empty(nv * 3, dtype=np.float32)
    me.vertex_normals.foreach_get("vector", nrm)
    tri = np.empty(nt * 3, dtype=np.int32)
    me.loop_triangles.foreach_get("vertices", tri)
    ev.to_mesh_clear()
    if mod:
        obj.modifiers.remove(mod)

    mw = np.array(obj.matrix_world, dtype=np.float64)
    pts = co.reshape(-1, 3).astype(np.float64)
    pts = pts @ mw[:3, :3].T + mw[:3, 3]
    nmat = np.linalg.inv(mw[:3, :3]).T
    nn = nrm.reshape(-1, 3).astype(np.float64) @ nmat.T
    nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-9)
    # Negative-scale objects (mirrored sides) flip winding.
    if np.linalg.det(mw[:3, :3]) < 0:
        tri = tri.reshape(-1, 3)[:, [0, 2, 1]].reshape(-1)
    pts = pts @ AXIS.T
    nn = nn @ AXIS.T
    return pts.astype(np.float32), nn.astype(np.float32), tri.astype(np.int32), tris_raw


# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------


def process(src_dir, out_dir, dry_run):
    layers = collections.defaultdict(list)  # layer -> list of structures
    for fname, cfg in SOURCES.items():
        path = os.path.join(src_dir, fname)
        if not os.path.exists(path):
            print(f"!! missing {path}")
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.fbx(filepath=path)
        depsgraph = bpy.context.evaluated_depsgraph_get()
        groups = collections.OrderedDict()
        kept = dropped = 0
        for obj in list(bpy.data.objects):
            if obj.type != "MESH" or DROP_NAME.search(obj.name):
                continue
            mats = [m.name for m in obj.data.materials if m]
            material = mats[0] if mats else ""
            if material in DROP_MATERIAL:
                continue
            chain = list(ancestors(obj))
            cls = classify(cfg["system"], obj.name, material, [obj.name] + chain)
            if cls is None:
                dropped += 1
                continue
            layer, tissue = cls
            data = extract(obj, cfg["decimate"], depsgraph)
            if data is None:
                continue
            pts, nn, tri, tris_raw = data
            # Lighter version for when the structure is far away or small on screen (level of detail).
            lo = None
            # Thin tubes (vessels, nerves) fall apart when decimated further: they keep one level.
            if LOD < 1 and cfg["system"] not in NO_LOD and len(tri) // 3 * LOD >= MIN_TRIS:
                lo = extract(obj, cfg["decimate"] * LOD, depsgraph)
            center = (pts.min(0) + pts.max(0)) / 2
            size = pts.max(0) - pts.min(0)
            # Drop annotation geometry floating outside the body.
            if abs(center[0]) > 0.6 or center[1] < -0.05 or center[1] > 1.9 or abs(center[2]) > 0.5 or size.max() > 2.2:
                dropped += 1
                continue
            motion = motion_for(layer, tissue, obj.name, chain)
            separate = (tris_raw >= MERGE_BELOW or bool(KEEP_SEPARATE.search(obj.name))
                        or display_name(obj.name).lower() in REFERENCED)
            if layer == "skin":
                key = ("skin", motion)
                label = "Skin – chest wall" if motion else "Skin"
            elif separate:
                key = ("solo", obj.name)
                label = display_name(obj.name)
            else:
                parent = next((c for c in chain if not c.endswith("-line")), "") or cfg["system"]
                key = ("group", layer, tissue, motion, parent)
                label = display_name(parent)
            g = groups.setdefault(key, {"layer": layer, "tissue": tissue, "motion": motion, "name": label,
                                         "parts": [], "lo": [], "members": [], "groups": set()})
            g["lo"].append(lo[:3] if lo else (pts, nn, tri))
            g["groups"].update(display_name(c) for c in chain if c.endswith(".g") or c in ("Brainstem",))
            g["parts"].append((pts, nn, tri))
            g["members"].append(display_name(obj.name))
            kept += 1
        for g in groups.values():
            layers[g["layer"]].append(g)
        print(f"{fname}: kept {kept} objects -> {len(groups)} structures (dropped {dropped})")

    summary = {}
    for layer, items in layers.items():
        tris = sum(len(t) // 3 for g in items for (_, _, t) in g["parts"])
        summary[layer] = (len(items), tris)
    total = sum(v[1] for v in summary.values())
    for layer, (n, t) in sorted(summary.items()):
        print(f"  {layer:9s} {n:5d} structures {t:9d} triangles")
    print(f"  TOTAL     {sum(v[0] for v in summary.values()):5d} structures {total:9d} triangles")
    if dry_run:
        return
    write_usd(layers, out_dir, START_ID, KEEP_MANIFEST)


def write_usd(layers, out_dir, start_id=0, keep=None):
    from pxr import Gf, Sdf, Usd, UsdGeom, UsdUtils, Vt

    os.makedirs(out_dir, exist_ok=True)
    manifest = {"version": 1, "units": "meters", "up": "y", "layers": {}, "structures": {}}
    if keep:
        # Layers kept from an earlier build (e.g. the cleaned skin) and the female model, unchanged.
        with open(keep) as f:
            old = json.load(f)
        for layer in KEEP_LAYERS:
            if layer in old["layers"]:
                manifest["layers"][layer] = old["layers"][layer]
        if "femaleLayers" in old:
            manifest["femaleLayers"] = old["femaleLayers"]
        for sid, st in old["structures"].items():
            if st["layer"] in KEEP_LAYERS or sid.startswith("f"):
                manifest["structures"][sid] = st
    counter = start_id
    for layer, items in sorted(layers.items()):
        usda = os.path.join(out_dir, f"_{layer}.usdc")
        stage = Usd.Stage.CreateNew(usda)
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)
        root = UsdGeom.Xform.Define(stage, f"/{layer}")
        stage.SetDefaultPrim(root.GetPrim())
        ids = []
        for g in items:
            counter += 1
            sid = f"s{counter:04d}"
            def merged(parts):
                pts = np.concatenate([p for p, _, _ in parts])
                nn = np.concatenate([n for _, n, _ in parts])
                offs = np.cumsum([0] + [len(p) for p, _, _ in parts][:-1])
                tri = np.concatenate([t + o for (_, _, t), o in zip(parts, offs)])
                return pts, nn, tri

            def define(path, pts, nn, tri):
                mesh = UsdGeom.Mesh.Define(stage, path)
                mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(pts))
                mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(nn))
                mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
                mesh.CreateFaceVertexCountsAttr(Vt.IntArray.FromNumpy(np.full(len(tri) // 3, 3, dtype=np.int32)))
                mesh.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(tri))
                mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
                mesh.CreateDoubleSidedAttr(False)
                a, b = pts.min(0), pts.max(0)
                mesh.CreateExtentAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float, a)), Gf.Vec3f(*map(float, b))]))

            pts, nn, tri = merged(g["parts"])
            lpts, lnn, ltri = merged(g["lo"]) if g.get("lo") else (pts, nn, tri)
            if LOD < 1 and len(ltri) < len(tri) * 0.8:
                # Two levels under one transform: the app shows "hi" up close and "lo" from afar.
                UsdGeom.Xform.Define(stage, f"/{layer}/{sid}")
                define(f"/{layer}/{sid}/hi", pts, nn, tri)
                define(f"/{layer}/{sid}/lo", lpts, lnn, ltri)
            else:
                define(f"/{layer}/{sid}", pts, nn, tri)
            lo, hi = pts.min(0), pts.max(0)
            members = sorted(set(g["members"]))
            manifest["structures"][sid] = {
                "name": g["name"],
                "layer": layer,
                "tissue": g["tissue"],
                "motion": g["motion"],
                "min": [round(float(v), 4) for v in lo],
                "max": [round(float(v), 4) for v in hi],
                "triangles": int(len(tri) // 3),
                "sex": "male" if MALE_ONLY.search(g["name"]) else "",
                "members": members[:40] if len(members) > 1 else [],
                "groups": sorted(gr for gr in g.get("groups", ()) if gr and gr != g["name"]),
            }
            ids.append(sid)
        if keep and CARRY:
            # Structures missing from these sources, copied unchanged from the earlier build.
            old_dir = os.path.dirname(keep)
            for sid, st in old["structures"].items():
                if st["layer"] != layer or st["name"] not in CARRY or not sid.startswith("s"):
                    continue
                src = Usd.Stage.Open(os.path.join(old_dir, old["layers"][layer]["file"]))
                prim = next((p for p in src.Traverse() if p.GetName() == sid), None)
                if prim is None:
                    continue
                Sdf.CopySpec(src.Flatten(), prim.GetPath(), stage.GetRootLayer(), Sdf.Path(f"/{layer}/{sid}"))
                manifest["structures"][sid] = st
                ids.append(sid)
                print(f"  carried over {st['name']} ({sid})")
        stage.GetRootLayer().Save()
        usdz = os.path.join(out_dir, f"{layer}.usdz")
        if os.path.exists(usdz):
            os.remove(usdz)
        if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usda), usdz):
            raise RuntimeError(f"usdz packaging failed for {layer}")
        os.remove(usda)
        manifest["layers"][layer] = {"file": f"{layer}.usdz", "structures": ids}
        print(f"wrote {usdz} ({os.path.getsize(usdz) / 1e6:.1f} MB, {len(ids)} structures)")
    with open(os.path.join(out_dir, "manifest.json"), "w") as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
    print("wrote manifest.json")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--profile", default="classic", choices=sorted(PROFILES))
    ap.add_argument("--ratio", action="append", default=[], help="system=decimate ratio, e.g. muscles=0.5")
    ap.add_argument("--start-id", type=int, default=0, help="first structure number (avoid clashes with kept ids)")
    ap.add_argument("--merge-below", type=int, default=MERGE_BELOW, help="merge objects with fewer source triangles")
    ap.add_argument("--lod", type=float, default=1.0, help="also write a lighter level (this fraction of the triangles)")
    ap.add_argument("--no-lod", action="append", default=[], help="system written at one level only (e.g. vessels)")
    ap.add_argument("--keep", help="manifest.json of an earlier build whose skin and female layers are kept")
    ap.add_argument("--keep-layer", action="append", default=[], help="layer kept from --keep (e.g. skin)")
    ap.add_argument("--carry", action="append", default=[], help="structure copied from --keep (e.g. Spleen)")
    ap.add_argument("--diseases", help="Resources/Diseases folder: structures they name are kept separate")
    args = ap.parse_args(argv)
    SOURCES = PROFILES[args.profile]
    for item in args.ratio:
        system, value = item.split("=")
        for cfg in SOURCES.values():
            if cfg["system"] == system:
                cfg["decimate"] = float(value)
    START_ID = args.start_id
    MERGE_BELOW = args.merge_below
    LOD = args.lod
    NO_LOD = set(args.no_lod)
    KEEP_MANIFEST = args.keep
    KEEP_LAYERS = set(args.keep_layer)
    CARRY = set(args.carry)
    if args.diseases:
        REFERENCED = referenced_names(args.diseases)
        print(f"{len(REFERENCED)} structure names referenced by condition files")
    process(args.src, args.out, args.dry_run)
