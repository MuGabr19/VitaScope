#!/usr/bin/env python3
"""Cleans the skin meshes for translucent rendering and rewrites the USDZ in place.

The Z-Anatomy skin is assembled from region patches: their faces have inconsistent winding,
some patches are stacked on top of the base surface, and the breathing chest-wall skin lies
on top of the body skin. Drawn translucently, all of that shows as rectangles. This tool:
  1. keeps only the outer surface of the thick skin shell, oriented outward (ray casting),
  2. removes faces stacked on another face (the smaller piece loses),
  3. removes body-skin faces lying under the chest-wall skin,
  4. recomputes smooth normals welded across both meshes.

usage: python3 Tools/clean_skin.py VitaScope/Resources/Anatomy/skin.usdz [more.usdz …]
Needs the macOS `usdcat` and `usdzip` tools. Overwrites the input: keep a copy first.
"""
import collections, math, os, re, subprocess, sys, tempfile

WELD = 20000.0   # 0.05 mm


def wkey(p):
    return (round(p[0] * WELD), round(p[1] * WELD), round(p[2] * WELD))


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def norm(a):
    l = math.sqrt(dot(a, a))
    return (a[0] / l, a[1] / l, a[2] / l) if l > 0 else (0.0, 1.0, 0.0)


class Mesh:
    def __init__(self, name, block, points, idx):
        self.name, self.block, self.P, self.idx = name, block, points, idx

    @property
    def faces(self):
        return [tuple(self.idx[i:i + 3]) for i in range(0, len(self.idx), 3)]


def parse(usda):
    meshes = []
    for m in re.finditer(r'(    def Mesh "(\w+)"\n    \{\n.*?\n    \})', usda, re.S):
        block, name = m.group(1), m.group(2)
        pts = re.search(r'point3f\[\] points = \[(.*?)\]', block, re.S).group(1)
        P = [tuple(float(x) for x in t.split(',')) for t in re.findall(r'\(([^)]*)\)', pts)]
        idx = [int(x) for x in re.search(r'int\[\] faceVertexIndices = \[(.*?)\]', block, re.S).group(1).split(',')]
        meshes.append(Mesh(name, block, P, idx))
    return meshes


def pieces(mesh, faces):
    """Connected pieces over welded vertices → piece id per face."""
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for f in faces:
        ks = [wkey(mesh.P[v]) for v in f]
        for k in ks[1:]:
            ra, rb = find(ks[0]), find(k)
            if ra != rb:
                parent[rb] = ra
    return [find(wkey(mesh.P[f[0]])) for f in faces]


def face_geo(P, f):
    a, b, c = P[f[0]], P[f[1]], P[f[2]]
    return ((a[0] + b[0] + c[0]) / 3, (a[1] + b[1] + c[1]) / 3, (a[2] + b[2] + c[2]) / 3), norm(cross(sub(b, a), sub(c, a))), a


class Grid:
    """Uniform grid over triangles for ray casting."""
    def __init__(self, tris, cell=0.02):
        self.cell, self.tris = cell, tris
        self.cells = collections.defaultdict(list)
        for i, (a, b, c) in enumerate(tris):
            lo = [math.floor(min(a[k], b[k], c[k]) / cell) for k in range(3)]
            hi = [math.floor(max(a[k], b[k], c[k]) / cell) for k in range(3)]
            for x in range(lo[0], hi[0] + 1):
                for y in range(lo[1], hi[1] + 1):
                    for z in range(lo[2], hi[2] + 1):
                        self.cells[(x, y, z)].append(i)
        ks = list(self.cells)
        self.lo = [min(k[i] for k in ks) for i in range(3)]
        self.hi = [max(k[i] for k in ks) for i in range(3)]

    def hits(self, o, d, skip):
        """True if the ray o + t·d (t > 0) hits any triangle other than `skip` (3D DDA traversal)."""
        cell = self.cell
        c = [math.floor(o[k] / cell) for k in range(3)]
        step = [1 if d[k] > 0 else -1 for k in range(3)]
        tmax, tdelta = [], []
        for k in range(3):
            if abs(d[k]) < 1e-12:
                tmax.append(math.inf); tdelta.append(math.inf)
            else:
                edge = (c[k] + (1 if d[k] > 0 else 0)) * cell
                tmax.append((edge - o[k]) / d[k]); tdelta.append(cell / abs(d[k]))
        tested = set()
        while all(self.lo[k] - 1 <= c[k] <= self.hi[k] + 1 for k in range(3)):
            for i in self.cells.get(tuple(c), ()):
                if i == skip or i in tested:
                    continue
                tested.add(i)
                a, b, cc = self.tris[i]
                e1, e2 = sub(b, a), sub(cc, a)
                pv = cross(d, e2)
                det = dot(e1, pv)
                if abs(det) < 1e-14:
                    continue
                tv = sub(o, a)
                u = dot(tv, pv) / det
                if u < 0 or u > 1:
                    continue
                qv = cross(tv, e1)
                v = dot(d, qv) / det
                if v < 0 or u + v > 1:
                    continue
                if dot(e2, qv) / det > 1e-5:
                    return True
            k = 0 if tmax[0] <= tmax[1] and tmax[0] <= tmax[2] else (1 if tmax[1] <= tmax[2] else 2)
            c[k] += step[k]
            tmax[k] += tdelta[k]
        return False


def outer_shell(meshes, faces):
    """Keeps only faces that can see outside along their normal (one side or the other),
    oriented toward that side. Inner layers of the thick skin shell are removed."""
    tris, owner = [], []
    for m in meshes:
        for j, f in enumerate(faces[m.name]):
            tris.append(tuple(m.P[v] for v in f))
            owner.append((m.name, j))
    grid = Grid(tris)
    keep = {m.name: [] for m in meshes}
    for i, (a, b, c) in enumerate(tris):
        n = norm(cross(sub(b, a), sub(c, a)))
        o = ((a[0] + b[0] + c[0]) / 3, (a[1] + b[1] + c[1]) / 3, (a[2] + b[2] + c[2]) / 3)
        name, j = owner[i]
        f = faces[name][j]
        eps = 2e-4
        if not grid.hits((o[0] + n[0] * eps, o[1] + n[1] * eps, o[2] + n[2] * eps), n, i):
            keep[name].append(f)
        elif not grid.hits((o[0] - n[0] * eps, o[1] - n[1] * eps, o[2] - n[2] * eps), (-n[0], -n[1], -n[2]), i):
            keep[name].append((f[0], f[2], f[1]))
    return keep


def dedupe(mesh, faces):
    """Removes exact duplicates (same welded vertices, either winding)."""
    seen, out = set(), []
    for f in faces:
        k = frozenset(wkey(mesh.P[v]) for v in f)
        if k not in seen:
            seen.add(k)
            out.append(f)
    return out


def inside(p, a, b, c, n):
    """Is p (already near the plane) inside triangle abc with normal n?"""
    for u, v in ((a, b), (b, c), (c, a)):
        if dot(cross(sub(v, u), sub(p, u)), n) < -1e-12:
            return False
    return True


def remove_stacked(mesh, faces):
    """Removes faces lying on top of another face (centroid inside it, within 1 mm of its plane);
    the face in the smaller connected piece goes, the later one on ties."""
    pid = pieces(mesh, faces)
    size = collections.Counter(pid)
    geo = [face_geo(mesh.P, f) for f in faces]
    cell = 0.006
    grid = collections.defaultdict(list)
    for i, f in enumerate(faces):
        pts = [mesh.P[v] for v in f]
        lo = [math.floor(min(p[k] for p in pts) / cell) for k in range(3)]
        hi = [math.floor(max(p[k] for p in pts) / cell) for k in range(3)]
        for x in range(lo[0], hi[0] + 1):
            for y in range(lo[1], hi[1] + 1):
                for z in range(lo[2], hi[2] + 1):
                    grid[(x, y, z)].append(i)
    drop = [False] * len(faces)
    for i, (c, n, _) in enumerate(geo):
        if drop[i]:
            continue
        for j in grid[tuple(int(math.floor(x / cell)) for x in c)]:
            if j == i or drop[j]:
                continue
            cj, nj, aj = geo[j]
            if abs(dot(n, nj)) < 0.9 or abs(dot(sub(c, aj), nj)) > 0.001:
                continue
            a, b, cc = (mesh.P[v] for v in faces[j])
            if not inside(c, a, b, cc, nj):
                continue
            if size[pid[i]] < size[pid[j]] or (size[pid[i]] == size[pid[j]] and i > j):
                drop[i] = True
                break
            drop[j] = True
    return [f for f, d in zip(faces, drop) if not d]


def remove_covered(mesh, faces, other, ofaces):
    cell = 0.006
    grid = collections.defaultdict(list)
    for f in ofaces:
        c, n, a = face_geo(other.P, f)
        grid[tuple(int(math.floor(x / cell)) for x in c)].append((c, n, a))
    out = []
    for f in faces:
        c, n, _ = face_geo(mesh.P, f)
        k = tuple(int(math.floor(x / cell)) for x in c)
        covered = any(math.dist(c, oc) < 0.006 and abs(dot(sub(c, oa), on)) < 0.003
                      for dx in (-1, 0, 1) for dy in (-1, 0, 1) for dz in (-1, 0, 1)
                      for oc, on, oa in grid[(k[0] + dx, k[1] + dy, k[2] + dz)])
        if not covered:
            out.append(f)
    return out


def fmt(v):
    return "%.7g" % v


def rewrite(mesh, faces, normals):
    used = sorted(set(v for f in faces for v in f))
    remap = {v: i for i, v in enumerate(used)}
    P = [mesh.P[v] for v in used]
    N = [normals[v] for v in used]
    idx = [remap[v] for f in faces for v in f]
    lo = [min(p[i] for p in P) for i in range(3)]
    hi = [max(p[i] for p in P) for i in range(3)]
    b = mesh.block
    b = re.sub(r'float3\[\] extent = \[.*?\]', 'float3[] extent = [(%s), (%s)]' % (", ".join(map(fmt, lo)), ", ".join(map(fmt, hi))), b, flags=re.S)
    b = re.sub(r'int\[\] faceVertexCounts = \[.*?\]', 'int[] faceVertexCounts = [%s]' % ", ".join(["3"] * len(faces)), b, flags=re.S)
    b = re.sub(r'int\[\] faceVertexIndices = \[.*?\]', 'int[] faceVertexIndices = [%s]' % ", ".join(map(str, idx)), b, flags=re.S)
    b = re.sub(r'normal3f\[\] normals = \[.*?\]', 'normal3f[] normals = [%s]' % ", ".join("(%s)" % ", ".join(map(fmt, n)) for n in N), b, flags=re.S)
    b = re.sub(r'point3f\[\] points = \[.*?\]', 'point3f[] points = [%s]' % ", ".join("(%s)" % ", ".join(map(fmt, p)) for p in P), b, flags=re.S)
    return b


def clean(usdz):
    tmp = tempfile.mkdtemp()
    subprocess.run(["unzip", "-q", "-o", usdz, "-d", tmp], check=True)
    usdc = [f for f in os.listdir(tmp) if f.endswith(".usdc")][0]
    usda = subprocess.run(["usdcat", os.path.join(tmp, usdc)], check=True, capture_output=True, text=True).stdout
    meshes = parse(usda)
    faces = {m.name: dedupe(m, m.faces) for m in meshes}
    total = sum(len(f) for f in faces.values())
    faces = outer_shell(meshes, faces)
    print(f"outer shell: kept {sum(len(f) for f in faces.values())} of {total} faces")
    for m in meshes:
        n0 = len(faces[m.name])
        faces[m.name] = remove_stacked(m, faces[m.name])
        print(f"{m.name}: {n0 - len(faces[m.name])} stacked removed")
    main = max(meshes, key=lambda m: len(faces[m.name]))
    for m in meshes:
        if m is not main:
            before = len(faces[main.name])
            faces[main.name] = remove_covered(main, faces[main.name], m, faces[m.name])
            print(f"{main.name}: {before - len(faces[main.name])} faces under {m.name} removed")
    # Smooth normals welded across all meshes of the file.
    acc = collections.defaultdict(lambda: [0.0, 0.0, 0.0])
    for m in meshes:
        for f in faces[m.name]:
            a, b, c = (m.P[v] for v in f)
            n = cross(sub(b, a), sub(c, a))
            for v in f:
                s = acc[wkey(m.P[v])]
                s[0] += n[0]; s[1] += n[1]; s[2] += n[2]
    for m in meshes:
        normals = [norm(tuple(acc[wkey(p)])) for p in m.P]
        usda = usda.replace(m.block, rewrite(m, faces[m.name], normals))
    out_a = os.path.join(tmp, "clean.usda")
    open(out_a, "w").write(usda)
    out_c = os.path.join(tmp, usdc)
    subprocess.run(["usdcat", out_a, "-o", out_c], check=True)
    os.remove(usdz)
    subprocess.run(["usdzip", usdz, usdc], check=True, cwd=tmp, capture_output=True)
    print("wrote", usdz)


if __name__ == "__main__":
    for path in sys.argv[1:]:
        clean(os.path.abspath(path))
