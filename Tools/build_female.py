"""
VitaScope female anatomy pipeline.

Adds female-specific structures from the Human Reference Atlas (HuBMAP CCF 3D
reference object library, Visible Human Female, CC BY 4.0) to the assets built
by build_anatomy.py:

  * female skin (body shape, breasts) with the arms brought down to match the atlas skeleton
  * female bony pelvis (ilium, ischium, pubis, sacrum, coccyx)
  * uterus, cervix, ovaries, fallopian tubes, vagina, uterine ligaments
  * uterine arteries and veins

Writes <layer>_female.usdz files and appends them to manifest.json
("femaleLayers" + structures with "sex": "female").

    python build_female.py --hra <folder with VH_F_United.glb and v1.1 organ glbs> --out <Resources/Anatomy>
"""
import argparse
import json
import math
import os
import re
import sys

import bpy
import numpy as np
from mathutils import Vector

# Z-up (Blender) -> Y-up (RealityKit): (x, y, z) -> (x, z, -y)
AXIS = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=np.float64)
FEET_OFFSET = 0.862          # VH_F_United is centred on the origin; the atlas stands on z = 0

# Arm repose: rotate the abducted arms of the VH female skin toward the body.
SHOULDER_PIVOT = (0.165, 1.395)   # (|x|, z) after FEET_OFFSET, metres
ARM_ROTATION_DEG = 14.0
BLEND_START_DEG, BLEND_END_DEG = 9.0, 17.0

PELVIS_BONES = re.compile(r"^VHF_(ilium|ischium|pubis)_compact_bone_(L|R)$|^VHF_sacrum$|^VHF_coccyx$")

ORGAN_FILES = {
    # file: [(object-name regex, display name, layer, tissue)]
    "VH_F_Uterus.glb": [(r"cervi", "Cervix of uterus", "organs", "uterus"),
                        (r".", "Uterus", "organs", "uterus")],
    "VH_F_Ovary_L.glb": [(r".", "Ovary (left)", "organs", "ovary")],
    "VH_F_Ovary_R.glb": [(r".", "Ovary (right)", "organs", "ovary")],
    "VH_F_Fallopian_Tube_L.glb": [(r".", "Uterine tube (left)", "organs", "uterus")],
    "VH_F_Fallopian_Tube_R.glb": [(r".", "Uterine tube (right)", "organs", "uterus")],
    "VH_F_Vagina.glb": [(r".", "Vagina", "organs", "uterus")],
    "VH_F_Ligaments_Uterus_Ovaries.glb": [(r".", "Ligaments of uterus and ovaries", "organs", "tendon")],
    "VH_F_Blood_Vasculature_Uterus.glb": [(r"artery", "Uterine artery", "arteries", "artery"),
                                          (r"vein", "Uterine vein", "veins", "vein")],
}


def mesh_arrays(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    nv, nt = len(me.vertices), len(me.loop_triangles)
    co = np.empty(nv * 3, np.float32); me.vertices.foreach_get("co", co)
    nn = np.empty(nv * 3, np.float32); me.vertex_normals.foreach_get("vector", nn)
    tri = np.empty(nt * 3, np.int32); me.loop_triangles.foreach_get("vertices", tri)
    ev.to_mesh_clear()
    mw = np.array(obj.matrix_world, dtype=np.float64)
    pts = co.reshape(-1, 3) @ mw[:3, :3].T + mw[:3, 3]
    nrm = nn.reshape(-1, 3) @ np.linalg.inv(mw[:3, :3])
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    tri = tri.reshape(-1, 3)
    if np.linalg.det(mw[:3, :3]) < 0:
        tri = tri[:, [0, 2, 1]]
    return pts, nrm, tri


def weld(obj):
    """glTF imports split every vertex per face; weld them so decimation keeps the shape."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(obj.data)
    bm.free()


def decimate(obj, ratio):
    weld(obj)
    if ratio < 0.999:
        mod = obj.modifiers.new("dec", "DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True


def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in set(bpy.data.objects) - before if o.type == "MESH"]


def repose_arms(pts, nrm):
    """Rotate arm vertices about the shoulder pivot in the frontal (x, z) plane."""
    out_p, out_n = pts.copy(), nrm.copy()
    px, pz = SHOULDER_PIVOT
    for side in (1.0, -1.0):
        sel = (pts[:, 0] * side) > 0
        rx = pts[sel, 0] * side - px
        rz = pts[sel, 2] - pz
        angle = np.degrees(np.arctan2(rx, -rz))            # 0 = straight down, + = outward
        t = np.clip((angle - BLEND_START_DEG) / (BLEND_END_DEG - BLEND_START_DEG), 0, 1)
        w = t * t * (3 - 2 * t)
        above = np.clip(rz / 0.08, 0, 1)                    # fade out above the shoulder
        w *= 1 - above * above * (3 - 2 * above)
        phi = np.radians(ARM_ROTATION_DEG) * w
        c, s = np.cos(phi), np.sin(phi)
        nx = rx * c + rz * s
        nz = -rx * s + rz * c
        out_p[sel, 0] = (nx + px) * side
        out_p[sel, 2] = nz + pz
        n_x = nrm[sel, 0] * side
        n_z = nrm[sel, 2]
        out_n[sel, 0] = (n_x * c + n_z * s) * side
        out_n[sel, 2] = -n_x * s + n_z * c
    return out_p, out_n


def to_body(pts, nrm):
    return (pts @ AXIS.T).astype(np.float32), (nrm @ AXIS.T).astype(np.float32)


def main(hra, out):
    structures = []   # (name, layer, tissue, motion, pts, nrm, tri)

    # --- Skin + pelvis from the combined, correctly placed female body ------------
    bpy.ops.wm.read_factory_settings(use_empty=True)
    united = import_glb(os.path.join(hra, "VH_F_United.glb"))
    by_name = {o.name: o for o in united}
    skin = by_name["VHF_skin"]
    decimate(skin, 0.6)
    p, n, t = mesh_arrays(skin)
    p[:, 2] += FEET_OFFSET
    p, n = repose_arms(p, n)
    # Split the chest wall so it can follow breathing.
    centroids = p[t].mean(axis=1)
    chest = (centroids[:, 2] > 1.05) & (centroids[:, 2] < 1.45) & (np.abs(centroids[:, 0]) < 0.2)
    for name, mask, motion in (("Skin", ~chest, ""), ("Skin – chest wall", chest, "chestSkin")):
        sub = t[mask]
        used = np.unique(sub)
        remap = np.full(len(p), -1, np.int64); remap[used] = np.arange(len(used))
        bp, bn = to_body(p[used], n[used])
        structures.append((name, "skin", "skin", motion, bp, bn, remap[sub]))

    pelvis_lo, pelvis_hi = np.full(3, 1e9), np.full(3, -1e9)
    for o in united:
        m = PELVIS_BONES.match(o.name)
        if not m:
            continue
        decimate(o, 0.5)
        p, n, t = mesh_arrays(o)
        pelvis_lo = np.minimum(pelvis_lo, p.min(0)); pelvis_hi = np.maximum(pelvis_hi, p.max(0))
        p[:, 2] += FEET_OFFSET
        bone = m.group(1) or ("sacrum" if "sacrum" in o.name else "coccyx")
        side = {"L": " (left)", "R": " (right)"}.get(m.group(2) or "", "")
        label = {"ilium": "Ilium", "ischium": "Ischium", "pubis": "Pubis"}.get(bone, bone.capitalize()) + side
        bp, bn = to_body(p, n)
        structures.append((label + " (female pelvis)", "skeleton", "bone", "", bp, bn, t))
    united_pelvis_center = (pelvis_lo + pelvis_hi) / 2

    # --- Reproductive organs live in the local frame of VH_F_Pelvis.glb -----------
    bpy.ops.wm.read_factory_settings(use_empty=True)
    local = import_glb(os.path.join(hra, "VH_F_Pelvis.glb"))
    lo, hi = np.full(3, 1e9), np.full(3, -1e9)
    for o in local:
        if "spongy" in o.name:
            continue
        p, _, _ = mesh_arrays(o)
        lo = np.minimum(lo, p.min(0)); hi = np.maximum(hi, p.max(0))
    offset = united_pelvis_center - (lo + hi) / 2
    offset[2] += FEET_OFFSET
    print("pelvis-local -> body offset", offset.round(4))

    for fname, rules in ORGAN_FILES.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        objs = import_glb(os.path.join(hra, fname))
        groups = {}
        for o in objs:
            for pattern, label, layer, tissue in rules:
                if re.search(pattern, o.name, re.I):
                    groups.setdefault((label, layer, tissue), []).append(o)
                    break
        for (label, layer, tissue), members in groups.items():
            parts = []
            for o in members:
                weld(o)
                p, n, t = mesh_arrays(o)
                parts.append((p + offset, n, t))
            offs = np.cumsum([0] + [len(a) for a, _, _ in parts][:-1])
            p = np.concatenate([a for a, _, _ in parts]); n = np.concatenate([b for _, b, _ in parts])
            t = np.concatenate([c + o for (_, _, c), o in zip(parts, offs)])
            bp, bn = to_body(p, n)
            structures.append((label, layer, tissue, "", bp, bn, t))

    # Align the female pelvis (and everything in it) to the atlas skeleton's hip bones so it
    # meets the atlas spine and femoral heads. Skin keeps the female body frame.
    manifest = json.load(open(os.path.join(out, "manifest.json")))
    hips = [v for v in manifest["structures"].values() if v["name"] in ("Hip bone (left)", "Hip bone (right)")]
    if hips:
        mlo = np.min([h["min"] for h in hips], axis=0); mhi = np.max([h["max"] for h in hips], axis=0)
        fem = [s for s in structures if s[0].startswith(("Ilium", "Ischium", "Pubis"))]
        flo = np.min([s[4].min(0) for s in fem], axis=0); fhi = np.max([s[4].max(0) for s in fem], axis=0)
        shift = ((mlo + mhi) / 2 - (flo + fhi) / 2).astype(np.float32)
        shift[0] = 0
        print("pelvic alignment shift", shift.round(4))
        structures = [(n, l, t, m, (p + shift) if l != "skin" else p, nn, tri) for (n, l, t, m, p, nn, tri) in structures]

    write(structures, out)


def write(structures, out):
    from pxr import Gf, Sdf, Usd, UsdGeom, UsdUtils, Vt

    manifest_path = os.path.join(out, "manifest.json")
    manifest = json.load(open(manifest_path))
    manifest["structures"] = {k: v for k, v in manifest["structures"].items() if not k.startswith("f")}
    manifest["femaleLayers"] = {}
    by_layer = {}
    for s in structures:
        by_layer.setdefault(s[1], []).append(s)
    counter = 0
    for layer, items in sorted(by_layer.items()):
        usdc = os.path.join(out, f"_{layer}_female.usdc")
        stage = Usd.Stage.CreateNew(usdc)
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)
        root = UsdGeom.Xform.Define(stage, f"/{layer}_female")
        stage.SetDefaultPrim(root.GetPrim())
        ids = []
        for name, _, tissue, motion, p, n, t in items:
            counter += 1
            sid = f"f{counter:04d}"
            tri = t.reshape(-1).astype(np.int32)
            mesh = UsdGeom.Mesh.Define(stage, f"/{layer}_female/{sid}")
            mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(p))
            mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(n))
            mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
            mesh.CreateFaceVertexCountsAttr(Vt.IntArray.FromNumpy(np.full(len(tri) // 3, 3, np.int32)))
            mesh.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(tri))
            mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
            lo, hi = p.min(0), p.max(0)
            mesh.CreateExtentAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float, lo)), Gf.Vec3f(*map(float, hi))]))
            manifest["structures"][sid] = {
                "name": name, "layer": layer, "tissue": tissue, "motion": motion,
                "min": [round(float(v), 4) for v in lo], "max": [round(float(v), 4) for v in hi],
                "triangles": int(len(tri) // 3), "members": [], "sex": "female",
            }
            ids.append(sid)
        stage.GetRootLayer().Save()
        usdz = os.path.join(out, f"{layer}_female.usdz")
        if os.path.exists(usdz):
            os.remove(usdz)
        UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usdc), usdz)
        os.remove(usdc)
        manifest["femaleLayers"][layer] = {"file": f"{layer}_female.usdz", "structures": ids}
        print(f"wrote {usdz} ({os.path.getsize(usdz) / 1e6:.1f} MB): " + ", ".join(i[0] for i in items))
    json.dump(manifest, open(manifest_path, "w"), ensure_ascii=False, separators=(",", ":"))
    print("updated manifest.json")


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("--hra", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    main(a.hra, a.out)
