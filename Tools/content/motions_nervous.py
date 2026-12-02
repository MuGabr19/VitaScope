"""Mechanism animations for the nervous-system stories (chapter index -> motions)."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from disease_json import load, save

def P(structure, rel=None):
    d = {"structure": structure}
    if rel: d["rel"] = rel
    return d

def A(along, **kw):
    d = {"along": along}
    d.update(kw)
    return d

def flow(kind, path, count=6, size=None, duration=3, loop=True):
    m = {"type": "flow", "kind": kind, "count": count, "duration": duration, "path": path}
    if size: m["size"] = size
    if not loop: m["loop"] = False
    return m

def grow(a, b, duration=4):
    return {"type": "grow", "from": a, "to": b, "duration": duration}

def wave(seq, period=0.7, cumulative=False):
    m = {"type": "wave", "sequence": seq, "period": period}
    if cumulative: m["cumulative"] = True
    return m

def pulse(at, kind="impulse", radius=0.04, period=1.6):
    return {"type": "pulse", "at": at, "kind": kind, "radius": radius, "period": period}

LMCA1 = "^Middle cerebral artery \\(M1-segment\\) \\(left\\)$"
LMCA3 = "^Middle cerebral artery \\(M3 segment\\) \\(left\\)$"
LICA = "^Internal carotid artery \\(left\\)$"
LCCA = "^Left common carotid artery$"
MOTOR_L = P("^Frontal lobe$", [0.78, 0.85, 0.12])
CORD = "^Spinal dura$"

M = {
 "nervous/ischaemic-stroke": {
   0: [flow("blood", [A(LCCA), A(LICA), A(LMCA1), A(LMCA3)], count=16, size=0.0022, duration=2.6)],
   4: [flow("medicine", [A(LCCA), A(LICA), A(LMCA1, end=0.35)], count=10, size=0.0025, duration=2.4),
       pulse(P(LMCA1, [0.35, 0.5, 0.5]), "medicine", 0.02, 1.2)],
 },
 "nervous/haemorrhagic-stroke": {
   0: [flow("blood", [A(LICA), A(LMCA1), P("^Globus pallidus \\(left\\)$", [0.75, 0.5, 0.5])], count=10, size=0.002, duration=2.2)],
   1: [pulse(P("^Globus pallidus \\(left\\)$", [0.75, 0.5, 0.5]), "blood", 0.022, 0.9), grow(0.05, 0.45, 4)],
   2: [grow(0.35, 0.8, 5)],
   3: [pulse(P("^Globus pallidus \\(left\\)$", [0.75, 0.5, 0.5]), "fluid", 0.07, 2.2), grow(0.7, 1.0, 4)],
 },
 "nervous/subarachnoid-haemorrhage": {
   0: [flow("blood", [A("^Basilar artery$"), P("^Cerebral arterial circle$"), P("^Anterior cerebral artery \\(left\\)$")], count=12, size=0.0018, duration=2)],
   1: [pulse(P("^Cerebral arterial circle$", [0.5, 0.5, 0.95]), "blood", 0.012, 0.8)],
   2: [pulse(P("^Cerebral arterial circle$", [0.5, 0.5, 0.95]), "blood", 0.08, 1.6),
       flow("blood", [P("^Cerebral arterial circle$", [0.5, 0.5, 0.95]), P("^Frontal lobe$", [0.5, 0.05, 0.85]), P("^Frontal lobe$", [0.6, 0.55, 1.0]), P("^Frontal lobe$", [0.7, 0.95, 0.7])], count=12, size=0.0025, duration=2.5),
       grow(0.3, 0.7, 3)],
   3: [pulse(P("^Walls of lateral ventricle$"), "fluid", 0.05, 2.0), grow(0.7, 1.0, 4)],
 },
 "nervous/alzheimers-disease": {
   0: [flow("impulse", [P("^Limbic lobe$", [0.75, 0.35, 0.35]), P("^Hippocampal commissure$"), P("^Frontal lobe$", [0.6, 0.55, 0.85])], count=6, duration=1.6)],
   1: [pulse(P("^Limbic lobe$", [0.7, 0.3, 0.4]), "protein", 0.035, 2.4),
       flow("protein", [P("^Limbic lobe$", [0.8, 0.2, 0.3]), P("^Limbic lobe$", [0.7, 0.35, 0.5]), P("^Limbic lobe$", [0.75, 0.25, 0.65])], count=10, size=0.0025, duration=5)],
   2: [grow(0.1, 0.5, 5)],
   3: [wave(["^Limbic lobe$", "^Temporal lobe$", "^Parietal lobe$", "^Frontal lobe$"], 0.9, cumulative=True), grow(0.4, 1.0, 5)],
   4: [flow("impulse", [P("^Limbic lobe$", [0.75, 0.35, 0.35]), P("^Hippocampal commissure$"), P("^Frontal lobe$", [0.6, 0.55, 0.85])], count=2, duration=3.2)],
 },
 "nervous/brain-tumour-glioblastoma": {
   1: [grow(0.02, 0.3, 4)],
   2: [grow(0.25, 0.75, 5), pulse(P("^Frontal lobe$", [0.75, 0.45, 0.55]), "fluid", 0.05, 2.2)],
   3: [flow("cells", [P("^Frontal lobe$", [0.75, 0.45, 0.55]), A("^Commissural fibres of telencephalon$"), P("^Frontal lobe$", [0.25, 0.45, 0.55])], count=7, size=0.0028, duration=4),
       grow(0.7, 1.0, 4)],
   5: [flow("medicine", [A(LICA), A(LMCA1), P("^Frontal lobe$", [0.75, 0.45, 0.55])], count=8, size=0.0022, duration=2.6)],
 },
 "nervous/meningioma": {
   0: [pulse(P("^Parietal lobe$", [0.78, 0.97, 0.6]), "immune", 0.03, 2.5)],
   1: [grow(0.05, 0.5, 5)],
   2: [pulse(P("^Parietal lobe$", [0.78, 0.92, 0.6]), "fluid", 0.045, 2.0), grow(0.5, 0.9, 4)],
 },
 "nervous/migraine": {
   0: [flow("impulse", [P("^Occipital lobe$", [0.5, 0.5, 0.2]), P("^Parietal lobe$", [0.5, 0.7, 0.5]), P("^Frontal lobe$", [0.5, 0.6, 0.7])], count=5, duration=1.8)],
   1: [wave(["^Occipital lobe$", "^Parietal lobe$", "^Temporal lobe$"], 1.1)],
   2: [flow("impulse", [A("^Trigeminal nerve \\(V\\) \\(left\\)$"), P("^Pons \\(left\\)$")], count=8, duration=1.4),
       pulse(P("^Middle meningeal artery \\(left\\)$"), "impulse", 0.03, 0.9)],
   3: [pulse(P("^Frontal lobe$", [0.75, 0.4, 0.9]), "impulse", 0.05, 0.9)],
 },
 "nervous/multiple-sclerosis": {
   0: [flow("impulse", [MOTOR_L, P("^Projections fibres of telencephalon$", [0.7, 0.5, 0.5]), P("^Brainstem$"), A(CORD)], count=8, duration=1.6)],
   1: [flow("immune", [A("^Basilar artery$"), P("^White matter of telencephalon \\(left\\)$", [0.5, 0.5, 0.5])], count=8, size=0.0022, duration=3),
       pulse(P("^White matter of telencephalon \\(left\\)$", [0.5, 0.5, 0.5]), "immune", 0.03, 1.8)],
   2: [grow(0.15, 0.6, 5)],
   3: [flow("impulse", [MOTOR_L, P("^Projections fibres of telencephalon$", [0.7, 0.5, 0.5]), P("^Brainstem$"), A(CORD)], count=3, duration=4.5)],
 },
 "nervous/parkinsons-disease": {
   0: [flow("dopamine", [P("^Midbrain \\(left\\)$"), P("^Corpus striatum$", [0.75, 0.5, 0.55])], count=10, size=0.0018, duration=1.4),
       flow("dopamine", [P("^Midbrain \\(right\\)$"), P("^Corpus striatum$", [0.25, 0.5, 0.55])], count=10, size=0.0018, duration=1.4)],
   1: [flow("dopamine", [P("^Midbrain \\(left\\)$"), P("^Corpus striatum$", [0.75, 0.5, 0.55])], count=3, size=0.0018, duration=2.2),
       flow("dopamine", [P("^Midbrain \\(right\\)$"), P("^Corpus striatum$", [0.25, 0.5, 0.55])], count=3, size=0.0018, duration=2.2),
       grow(0.05, 0.45, 5)],
   2: [wave(["^Corpus striatum$|^Dorsal striatum$", "^Globus pallidus \\((left|right)\\)$", "^Midbrain \\((left|right)\\)$"], 0.35)],
   5: [flow("medicine", [A("^Basilar artery$"), P("^Midbrain \\(left\\)$"), P("^Corpus striatum$", [0.75, 0.5, 0.55])], count=8, size=0.002, duration=2.4)],
 },
 "nervous/carpal-tunnel-syndrome": {
   0: [flow("impulse", [A("^Proper palmar digital branches of median nerve \\(right\\)$"), A("^Median nerve \\(right\\)$")], count=6, duration=1.8)],
   1: [flow("impulse", [A("^Proper palmar digital branches of median nerve \\(right\\)$"), P("^Carpal bones$", [0.6, 0.5, 0.7])], count=6, duration=1.4),
       pulse(P("^Carpal bones$", [0.6, 0.5, 0.7]), "impulse", 0.02, 1.0)],
   2: [pulse(P("^Proper palmar digital branches of median nerve \\(right\\)$"), "impulse", 0.03, 1.2)],
   3: [grow(0.5, 1.0, 4)],
 },
 "nervous/lumbar-disc-herniation": {
   0: [flow("impulse", [A(CORD), A("^Sciatic nerve \\(left\\)$"), A("^Tibial nerve \\(left\\)$")], count=8, duration=2.2)],
   1: [grow(0.05, 0.45, 4)],
   2: [pulse(P("^Vertebra L5$", [0.62, 0.86, 0.5]), "impulse", 0.03, 1.0),
       flow("impulse", [P("^Vertebra L5$", [0.62, 0.86, 0.5]), A("^Sciatic nerve \\(left\\)$"), A("^Tibial nerve \\(left\\)$")], count=8, duration=1.6)],
   3: [flow("impulse", [A("^Sciatic nerve \\(left\\)$"), A("^Tibial nerve \\(left\\)$")], count=10, duration=1.5)],
 },
}

def apply(table):
    for ref, chapters in table.items():
        d = load(ref)
        for i, motions in chapters.items():
            d["story"][i]["motions"] = motions
        save(d)
        print("updated", ref)

if __name__ == "__main__":
    apply(M)
