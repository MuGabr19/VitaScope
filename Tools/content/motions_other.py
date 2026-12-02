"""Mechanism animations for blood, endocrine, musculoskeletal and reproductive stories."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from motions_nervous import P, A, flow, grow, wave, pulse, apply
from motions_cardio import RA, RV, LA, LV, heart_circuit, ARTERIAL_OUT, LEG_ART_R
from motions_oncology import MARROW_OUT, MARROW

THY = P("^Thyroid gland$")
THY_OUT = [THY, P("^Superior vena cava$"), RA]
TO_THYROID = [P("^Aortic arch$"), A("^Right common carotid artery$"), THY]
PANC = P("^Pancreas$", [0.6, 0.5, 0.5])
TO_FOOT_R = LEG_ART_R + [A("^Dorsalis pedis artery \\(right\\)$")]
KNEE = P("^Tibia \\(right\\)$", [0.5, 0.97, 0.5])
HIP = P("^Femur \\(right\\)$", [0.7, 0.92, 0.5])
TUBE_R = "^Uterine tube \\(right\\)$"
UTERUS = P("^Uterus$")

M = {
 "blood/iron-deficiency-anaemia": {
   0: [flow("oxygen", MARROW_OUT, count=16, size=0.0022, duration=4)],
   1: [flow("blood", [P("^Stomach$", [0.4, 0.3, 0.6]), A("^Duodenum$")], count=6, size=0.002, duration=3), pulse(P("^Duodenum$"), "blood", 0.025, 1.6)],
   2: [flow("oxygen", MARROW_OUT, count=4, size=0.0018, duration=4.5)],
   3: heart_circuit(count=10, duration=1.8),
   4: [flow("medicine", [A("^Duodenum$"), P("^Superior mesenteric vein$"), MARROW], count=10, size=0.002, duration=4), flow("oxygen", MARROW_OUT, count=14, size=0.0022, duration=4)],
 },
 "blood/sickle-cell-disease": {
   0: [flow("oxygen", ARTERIAL_OUT, count=14, size=0.0026, duration=3)],
   1: [flow("protein", ARTERIAL_OUT, count=12, size=0.0026, duration=3.4)],
   2: [flow("protein", TO_FOOT_R[:5], count=10, size=0.003, duration=4, loop=False), pulse(P("^Femur \\(right\\)$", [0.5, 0.8, 0.5]), "impulse", 0.04, 1.0)],
   3: [grow(0.5, 0.9, 5)],
   4: [flow("protein", [RV, A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), P("^Inferior lobe of right lung$")], count=8, size=0.003, duration=3, loop=False)],
   5: [flow("fluid", ARTERIAL_OUT, count=10, size=0.0022, duration=3)],
 },
 "endocrine/hyperthyroidism-graves": {
   0: [flow("hormone", THY_OUT, count=8, size=0.0018, duration=3)],
   1: [flow("immune", TO_THYROID, count=10, size=0.002, duration=3), pulse(THY, "immune", 0.03, 1.5)],
   2: [grow(0.2, 0.7, 5), flow("hormone", THY_OUT, count=20, size=0.0018, duration=2)],
   3: heart_circuit(count=12, duration=1.6),
   4: [flow("medicine", TO_THYROID, count=10, size=0.002, duration=2.6), grow(0.7, 0.2, 5)],
 },
 "endocrine/hypothyroidism": {
   0: [flow("hormone", THY_OUT, count=10, size=0.0018, duration=3)],
   1: [flow("immune", TO_THYROID, count=10, size=0.002, duration=3), pulse(THY, "immune", 0.03, 1.5)],
   2: [flow("hormone", THY_OUT, count=2, size=0.0018, duration=4)],
   3: heart_circuit(count=6, duration=4.5),
   4: [flow("hormone", [P("^Stomach$"), A("^Duodenum$"), P("^Superior mesenteric vein$"), RA], count=10, size=0.0018, duration=4)],
 },
 "endocrine/type-2-diabetes": {
   0: [flow("hormone", [PANC, P("^Splenic vein$"), P("segment of liver")], count=10, size=0.0018, duration=3)],
   1: [flow("hormone", [PANC, P("^Splenic vein$"), P("segment of liver")], count=4, size=0.0018, duration=3), flow("protein", ARTERIAL_OUT, count=14, size=0.002, duration=3)],
   2: [flow("protein", [A("^Abdominal aorta$", end=0.3), A("^Left renal artery$"), P("^Kidney \\(left\\)$")], count=12, size=0.0018, duration=3), grow(0.3, 0.6, 5)],
   3: [flow("plaque", [A("^Ascending aorta$", end=0.15), A("^Left coronary artery$"), A("^Anterior interventricular artery", end=0.5)], count=10, size=0.0016, duration=3)],
   4: [flow("oxygen", TO_FOOT_R, count=4, size=0.0022, duration=5), pulse(P("^Phalanges of foot$"), "impulse", 0.03, 1.2)],
   5: [flow("medicine", [PANC, P("segment of liver")], count=8, size=0.002, duration=3), flow("hormone", [PANC, P("^Splenic vein$"), P("segment of liver")], count=10, size=0.0018, duration=3)],
 },
 "musculoskeletal/ankylosing-spondylitis": {
   1: [pulse(P("^Vertebra L5$", [0.5, 0.0, 0.5]), "immune", 0.04, 1.6)],
   2: [wave(["^Sacrum|^Vertebra L5$", "^Vertebra L4$", "^Vertebra L(1|2|3)$", "^Vertebra T1[0-2]$"], 0.8, cumulative=True), grow(0.3, 0.75, 5)],
   3: [grow(0.75, 1.0, 4)],
   5: [flow("medicine", [A("^Abdominal aorta$"), P("^Vertebra L5$", [0.5, 0.0, 0.5])], count=8, size=0.002, duration=3), grow(0.6, 0.2, 5)],
 },
 "musculoskeletal/gout": {
   0: [flow("oxygen", TO_FOOT_R, count=10, size=0.0022, duration=4)],
   1: [flow("stone", TO_FOOT_R + [P("^Phalanges of foot$")], count=12, size=0.0012, duration=4), grow(0.0, 0.3, 4)],
   2: [pulse(P("^Bones of foot$", [0.7, 0.2, 0.85]), "immune", 0.03, 1.2), pulse(P("^Bones of foot$", [0.7, 0.2, 0.85]), "impulse", 0.02, 0.7)],
   3: [grow(0.6, 1.0, 5)],
   4: [flow("medicine", TO_FOOT_R, count=10, size=0.002, duration=4), grow(0.6, 0.1, 5)],
 },
 "musculoskeletal/hip-fracture": {
   1: [grow(0.1, 0.5, 4), pulse(HIP, "impulse", 0.03, 1.2)],
   2: [pulse(HIP, "impulse", 0.04, 0.8), pulse(HIP, "blood", 0.03, 1.6)],
   4: [flow("medicine", [A("^External iliac artery \\(right\\)$"), A("^Femoral artery \\(right\\)$", end=0.2), HIP], count=8, size=0.002, duration=3)],
 },
 "musculoskeletal/knee-osteoarthritis": {
   1: [grow(0.1, 0.5, 5)],
   2: [pulse(KNEE, "fluid", 0.035, 1.8), grow(0.5, 0.8, 5)],
   3: [pulse(KNEE, "impulse", 0.03, 0.9)],
   5: [pulse(KNEE, "medicine", 0.03, 1.6)],
 },
 "musculoskeletal/osteoporosis": {
   0: [pulse(P("^Vertebra T12$"), "immune", 0.03, 2.2)],
   1: [grow(0.1, 0.55, 5)],
   2: [pulse(P("^Vertebra T12$"), "impulse", 0.04, 0.9), grow(0.55, 0.85, 4)],
   3: [wave(["^Vertebra T12$", "^Vertebra L1$", "^Vertebra T(10|11)$", "^Femur \\((left|right)\\)$"], 0.8, cumulative=True)],
   4: [flow("medicine", [A("^Abdominal aorta$"), P("^Vertebra L1$")], count=8, size=0.002, duration=3)],
 },
 "musculoskeletal/rheumatoid-arthritis": {
   0: [flow("oxygen", [A("^Radial artery \\(right\\)$"), P("^Metacarpal bones$")], count=8, size=0.002, duration=2.5)],
   1: [flow("immune", [A("^Radial artery \\(right\\)$"), P("^Metacarpal bones$")], count=12, size=0.002, duration=2.5), pulse(P("^Metacarpal bones$", [0.5, 0.9, 0.5]), "immune", 0.03, 1.4)],
   2: [grow(0.4, 0.85, 5)],
   3: [wave(["^Metacarpal bones$|^Phalanges of hand$", "^Carpal bones$", "^Tibia \\((left|right)\\)$", "lobe of (right|left) lung$"], 0.9, cumulative=True)],
   5: [flow("medicine", [A("^Radial artery \\(right\\)$"), P("^Metacarpal bones$")], count=10, size=0.002, duration=2.5), grow(0.6, 0.2, 5)],
 },
 "reproductive/ectopic-pregnancy": {
   0: [flow("sperm", [P("^Vagina$", [0.5, 0.2, 0.6]), P("^Cervix of uterus$"), UTERUS, A(TUBE_R)], count=10, size=0.0012, duration=4),
       flow("cells", [P("^Ovary \\(right\\)$"), A(TUBE_R), UTERUS], count=1, size=0.0025, duration=5)],
   1: [flow("cells", [P("^Ovary \\(right\\)$"), A(TUBE_R, end=0.5)], count=1, size=0.0025, duration=4, loop=False)],
   2: [grow(0.3, 0.7, 5)],
   3: [pulse(P(TUBE_R, [0.5, 0.5, 0.5]), "blood", 0.06, 1.1)],
 },
 "reproductive/endometriosis": {
   1: [flow("blood", [UTERUS, A(TUBE_R), P("^Ovary \\(right\\)$"), P("^Colon$")], count=10, size=0.002, duration=4)],
   2: [pulse(P("^Ovary \\(right\\)$"), "blood", 0.02, 1.4), pulse(P("^Colon$", [0.5, 0.2, 0.8]), "blood", 0.02, 1.4)],
   3: [grow(0.5, 1.0, 5)],
   4: [flow("hormone", [A("^Abdominal aorta$"), UTERUS], count=8, size=0.0018, duration=3), grow(0.7, 0.2, 5)],
 },
 "reproductive/ovarian-cyst": {
   1: [grow(0.1, 0.45, 5)],
   2: [grow(0.45, 0.8, 5)],
   3: [pulse(P("^Ovary \\(right\\)$"), "fluid", 0.05, 1.4)],
 },
 "reproductive/uterine-fibroids": {
   1: [grow(0.05, 0.4, 5)],
   2: [grow(0.4, 0.8, 5)],
   3: [flow("blood", [UTERUS, P("^Cervix of uterus$"), P("^Vagina$", [0.5, 0.2, 0.6])], count=10, size=0.002, duration=3)],
   4: [flow("hormone", [A("^Abdominal aorta$"), UTERUS], count=8, size=0.0018, duration=3), grow(0.8, 0.3, 5)],
 },
}

if __name__ == "__main__":
    apply(M)
