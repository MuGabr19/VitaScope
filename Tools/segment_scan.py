"""
Segment a patient's CT/MRI into individual organs with TotalSegmentator and export a
USDZ that VitaScope imports (Patient form → Imaging → "Import segmented organs").

Runs free on any Mac/PC (CPU works; Apple-silicon/NVIDIA GPUs are faster):

    pip install TotalSegmentator scikit-image usd-core
    python segment_scan.py <DICOM folder | scan.nii.gz> patient.usdz [--fast] [--mr]

Then AirDrop / Files-share patient.usdz to the iPhone.

Every organ becomes one mesh named after its TotalSegmentator class (liver, kidney_left,
lung_upper_lobe_right, aorta, vertebrae_L1, …) in VitaScope body coordinates
(metres, Y up, facing +Z, +X = patient's left), aligned to the app's anatomical atlas
using a shared landmark organ (lungs → liver → heart → kidneys → brain → bladder).
Organ volumes are written next to the USDZ as a CSV.
"""
import argparse
import csv
import json
import os
import re
import sys

import numpy as np

# Atlas landmark centres (body coordinates, metres) – computed from the app's manifest.
ATLAS_LANDMARKS = {
    "lung": (r"lobe of (right|left) lung$", None),
    "liver": (r"liver", None),
    "kidney": (r"^Kidney \((left|right)\)$", None),
    "heart": (r"^(Left|Right) (ventricle|atrium)$", None),
    "brain": (r"^(Frontal|Parietal|Occipital|Temporal) lobe$", None),
    "urinary_bladder": (r"^Urinary bladder$", None),
}

# A landmark is only trusted when the scan covers (nearly) all of it.
MIN_LANDMARK_ML = {"lung": 2500, "liver": 800, "kidney": 150, "heart": 300, "brain": 900, "urinary_bladder": 40}

# RAS (NIfTI, mm) → VitaScope body (m): x = left = −R, y = superior = S, z = anterior = A.
RAS_TO_BODY = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], dtype=np.float64) / 1000.0


def atlas_centres(manifest_path):
    centres = {}
    if not manifest_path or not os.path.exists(manifest_path):
        return centres
    structures = json.load(open(manifest_path))["structures"]
    for key, (pattern, _) in ATLAS_LANDMARKS.items():
        boxes = [(np.array(v["min"]), np.array(v["max"])) for v in structures.values()
                 if re.search(pattern, v["name"], re.I) and v.get("sex", "") != "female"]
        if boxes:
            lo = np.min([b[0] for b in boxes], axis=0)
            hi = np.max([b[1] for b in boxes], axis=0)
            centres[key] = (lo + hi) / 2
    return centres


def mesh_for(mask, affine, step):
    from skimage.filters import gaussian
    from skimage.measure import marching_cubes

    field = gaussian(mask.astype(np.float32), sigma=1.0)
    if field.max() < 0.5:
        return None
    verts, faces, _, _ = marching_cubes(field, level=0.5, step_size=step)
    ras = verts @ affine[:3, :3].T + affine[:3, 3]
    body = ras @ RAS_TO_BODY.T
    faces = faces.astype(np.int64)
    # Make the winding outward-facing (positive signed volume).
    v0, v1, v2 = body[faces[:, 0]], body[faces[:, 1]], body[faces[:, 2]]
    if np.einsum("ij,ij->i", v0, np.cross(v1, v2)).sum() < 0:
        faces = faces[:, [0, 2, 1]]
    normals = np.zeros_like(body)
    fn = np.cross(body[faces[:, 1]] - body[faces[:, 0]], body[faces[:, 2]] - body[faces[:, 0]])
    for c in range(3):
        np.add.at(normals, faces[:, c], fn)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    return body.astype(np.float32), normals.astype(np.float32), faces.astype(np.int32)


def write_usdz(meshes, offset, out_path):
    from pxr import Gf, Sdf, Usd, UsdGeom, UsdUtils, Vt

    usdc = os.path.splitext(out_path)[0] + "_tmp.usdc"
    stage = Usd.Stage.CreateNew(usdc)
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage, 1.0)
    root = UsdGeom.Xform.Define(stage, "/patient_scan")
    stage.SetDefaultPrim(root.GetPrim())
    for name, (p, n, f) in meshes.items():
        p = p + offset.astype(np.float32)
        prim_name = re.sub(r"[^A-Za-z0-9_]", "_", name)
        if prim_name[0].isdigit():
            prim_name = "_" + prim_name
        mesh = UsdGeom.Mesh.Define(stage, f"/patient_scan/{prim_name}")
        mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(p))
        mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(n))
        mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
        mesh.CreateFaceVertexCountsAttr(Vt.IntArray.FromNumpy(np.full(len(f), 3, np.int32)))
        mesh.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(f.reshape(-1)))
        mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
        lo, hi = p.min(0), p.max(0)
        mesh.CreateExtentAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float, lo)), Gf.Vec3f(*map(float, hi))]))
    stage.GetRootLayer().Save()
    if os.path.exists(out_path):
        os.remove(out_path)
    UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usdc), out_path)
    os.remove(usdc)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", help="DICOM folder or NIfTI file")
    ap.add_argument("output", help="output .usdz")
    ap.add_argument("--fast", action="store_true", help="3 mm model: much faster, coarser")
    ap.add_argument("--mr", action="store_true", help="input is MRI (uses the total_mr task)")
    ap.add_argument("--device", default="cpu", help="cpu | gpu | mps")
    ap.add_argument("--manifest", default=os.path.join(os.path.dirname(__file__), "..", "VitaScope", "Resources", "Anatomy", "manifest.json"))
    ap.add_argument("--min-voxels", type=int, default=150)
    args = ap.parse_args()

    from totalsegmentator.map_to_binary import class_map
    from totalsegmentator.python_api import totalsegmentator

    task = "total_mr" if args.mr else "total"
    print(f"Running TotalSegmentator ({task}{', fast' if args.fast else ''}) on {args.input} …")
    seg = totalsegmentator(args.input, None, ml=True, fast=args.fast, task=task, device=args.device, quiet=True)
    labels = np.asarray(seg.dataobj).astype(np.int32)
    affine = seg.affine
    voxel_ml = abs(np.linalg.det(affine[:3, :3])) / 1000.0
    names = class_map[task]

    present = [int(v) for v in np.unique(labels) if v != 0]
    print(f"{len(present)} structures found")
    step = 1 if max(np.abs(np.diag(affine[:3, :3]))) >= 2.5 else 2
    meshes, volumes = {}, []
    for value in present:
        name = names.get(value, f"label_{value}")
        mask = labels == value
        count = int(mask.sum())
        volumes.append((name, round(count * voxel_ml, 1)))
        if count < args.min_voxels:
            continue
        m = mesh_for(mask, affine, step)
        if m is not None:
            meshes[name] = m
            print(f"  {name:32s} {count * voxel_ml:9.1f} mL  {len(m[2]):7d} triangles")

    if not meshes:
        sys.exit("No structures large enough to mesh.")

    # Align to the atlas with the first landmark organ present in both.
    centres = atlas_centres(os.path.abspath(args.manifest))
    offset = np.zeros(3)
    volume_of = dict(volumes)
    for key in ATLAS_LANDMARKS:
        parts = [m[0] for n, m in meshes.items() if n.startswith(key)]
        covered = sum(v for n, v in volume_of.items() if n.startswith(key))
        if parts and key in centres and covered >= MIN_LANDMARK_ML.get(key, 0):
            pts = np.concatenate(parts)
            offset = centres[key] - (pts.min(0) + pts.max(0)) / 2
            print(f"aligned on {key}: offset {np.round(offset, 3)} m")
            break
    else:
        pts = np.concatenate([m[0] for m in meshes.values()])
        c = (pts.min(0) + pts.max(0)) / 2
        offset = np.array([-c[0], 0.0, -c[2]])
        print("no landmark organ found: centred horizontally only (adjust height in the app)")

    write_usdz(meshes, offset, args.output)
    csv_path = os.path.splitext(args.output)[0] + "_volumes.csv"
    with open(csv_path, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["structure", "volume_ml"])
        w.writerows(sorted(volumes))
    print(f"wrote {args.output} ({os.path.getsize(args.output) / 1e6:.1f} MB) and {csv_path}")


if __name__ == "__main__":
    main()
