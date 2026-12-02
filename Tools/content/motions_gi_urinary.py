"""Mechanism animations for kidney/urinary, digestive and liver–biliary stories."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from motions_nervous import P, A, flow, grow, wave, pulse, apply

KL, KR = P("^Kidney \\(left\\)$"), P("^Kidney \\(right\\)$")
PELVIS_L, PELVIS_R = P("^Renal pelvis \\(left\\)$"), P("^Renal pelvis \\(right\\)$")
BLADDER = P("^Urinary bladder$")
BLADDER_NECK = P("^Urinary bladder$", [0.5, 0.0, 0.6])
URINE_L = [PELVIS_L, A("^Ureter \\(left\\)$"), BLADDER]
URINE_R = [PELVIS_R, A("^Ureter \\(right\\)$"), BLADDER]
KIDNEY_BLOOD_L = [A("^Abdominal aorta$", end=0.3), A("^Left renal artery$"), KL]
LIVER = P("segment of liver")
PORTAL = [A("^Superior mesenteric vein$"), A("^Tributaries of hepatic portal vein$"), LIVER]
GB = P("^Gallbladder$", [0.5, 0.35, 0.5])
GB_NECK = P("^Gallbladder$", [0.7, 0.75, 0.35])
DUO = P("^Duodenum$", [0.7, 0.5, 0.6])
BILE = [GB_NECK, A("^Extrahepatic bile ducts$"), DUO]
OESO_FOOD = [A("^Oesophagus$"), P("^Stomach$", [0.6, 0.75, 0.5]), P("^Stomach$", [0.4, 0.35, 0.6]), P("^Stomach$", [0.15, 0.3, 0.5]), A("^Duodenum$")]
STOMACH_TOP = P("^Stomach$", [0.65, 0.85, 0.5])
SMALL_BOWEL = [P("^Duodenum$", [0.3, 0.2, 0.5]), P("^Jejunum$", [0.75, 0.85, 0.5]), P("^Jejunum$", [0.3, 0.7, 0.6]), P("^Jejunum$", [0.7, 0.45, 0.6]), P("^Jejunum$", [0.2, 0.25, 0.55]), P("^Ascending colon$", [0.5, 0.05, 0.5])]
LARGE_BOWEL = [A("^Ascending colon$"), A("^Transverse colon$"), A("^Descending colon$"), A("^Colon$")]
APPX_BASE, APPX_TIP = P("^Vermiform appendix$", [0.18, 0.5, 0.5]), P("^Vermiform appendix$", [0.85, 0.3, 0.5])

def urine(count=8, duration=3.5):
    return [flow("urine", URINE_L, count=count, size=0.0018, duration=duration), flow("urine", URINE_R, count=count, size=0.0018, duration=duration)]

def med(target, count=8):
    return flow("medicine", [A("^Abdominal aorta$", end=0.3), target], count=count, size=0.0022, duration=2.8)

M = {
 "urinary/kidney-stone": {
   0: urine(),
   1: [pulse(P("^Kidney \\(left\\)$", [0.45, 0.2, 0.45]), "stone", 0.012, 2.0), flow("stone", [P("^Kidney \\(left\\)$", [0.5, 0.5, 0.5]), P("^Kidney \\(left\\)$", [0.45, 0.2, 0.45])], count=8, size=0.0012, duration=4), grow(0.0, 0.2, 4)],
   2: [flow("stone", [PELVIS_L, A("^Ureter \\(left\\)$", end=0.22)], count=1, size=0.0045, duration=3.5, loop=False),
       flow("urine", [PELVIS_L, A("^Ureter \\(left\\)$", end=0.2)], count=8, size=0.0016, duration=2.5),
       pulse(P("^Ureter \\(left\\)$", [0.5, 0.78, 0.5]), "impulse", 0.03, 0.8)],
   3: [pulse(PELVIS_L, "urine", 0.035, 1.8), grow(0.5, 0.9, 5)],
   4: [pulse(P("^Ureter \\(left\\)$", [0.5, 0.78, 0.5]), "impulse", 0.02, 0.5),
       flow("stone", [P("^Ureter \\(left\\)$", [0.5, 0.78, 0.5]), A("^Ureter \\(left\\)$", start=0.25), BLADDER], count=6, size=0.0016, duration=4)],
   5: urine(count=16, duration=2.6),
 },
 "urinary/chronic-kidney-disease": {
   0: [flow("blood", KIDNEY_BLOOD_L, count=12, size=0.0022, duration=2.5)] + urine(),
   1: [flow("protein", URINE_L, count=10, size=0.0016, duration=3.5), flow("protein", URINE_R, count=10, size=0.0016, duration=3.5), grow(0.05, 0.4, 5)],
   2: urine(count=2, duration=5) + [grow(0.4, 0.8, 5)],
   3: [flow("fluid", [A("^Inferior vena cava-ab$"), A("^Common iliac vein \\(left\\)$"), A("^External iliac vein \\(left\\)$"), A("^Femoral vein \\(left\\)$"), A("^Popliteal vein \\(left\\)$")], count=10, size=0.0022, duration=4)],
   4: [med(KL), med(KR)],
 },
 "urinary/cystitis": {
   0: urine(),
   1: [flow("bacteria", [BLADDER_NECK, BLADDER, P("^Urinary bladder$", [0.4, 0.6, 0.5])], count=14, size=0.0016, duration=3)],
   2: [pulse(BLADDER, "immune", 0.035, 1.5), pulse(P("^Urinary bladder$", [0.5, 0.3, 0.5]), "bacteria", 0.02, 1.1)],
   3: [flow("bacteria", [BLADDER, A("^Ureter \\(right\\)$"), PELVIS_R, KR], count=10, size=0.0016, duration=4)],
   4: [med(BLADDER, 10)],
 },
 "urinary/pyelonephritis": {
   0: urine(),
   1: [flow("bacteria", [BLADDER_NECK, BLADDER, A("^Ureter \\(right\\)$"), PELVIS_R, KR], count=12, size=0.0016, duration=4.5)],
   2: [pulse(KR, "immune", 0.045, 1.5), grow(0.3, 0.65, 5)],
   3: [flow("bacteria", [KR, A("^Right renal vein$"), A("^Inferior vena cava-ab$"), A("^Inferior vena cava-th$")], count=10, size=0.0016, duration=3.5), grow(0.7, 1.0, 4)],
   5: [med(KR, 10), grow(0.6, 0.1, 5)],
 },
 "urinary/polycystic-kidney-disease": {
   0: urine(),
   1: [grow(0.05, 0.3, 5)],
   2: [grow(0.3, 0.8, 6)],
   3: urine(count=2, duration=5),
   5: [med(KL), med(KR)],
 },
 "urinary/benign-prostatic-hyperplasia": {
   0: [flow("urine", [BLADDER, P("^Male internal genitalia$", [0.5, 0.6, 0.26]), P("^Male internal genitalia$", [0.5, 0.3, 0.45])], count=10, size=0.0018, duration=2.5)],
   1: [grow(0.05, 0.45, 5)],
   2: [flow("urine", [BLADDER, P("^Male internal genitalia$", [0.5, 0.6, 0.26]), P("^Male internal genitalia$", [0.5, 0.3, 0.45])], count=3, size=0.0016, duration=4.5)],
   3: [flow("urine", [BLADDER, A("^Ureter \\(left\\)$"), PELVIS_L], count=8, size=0.0018, duration=4), flow("urine", [BLADDER, A("^Ureter \\(right\\)$"), PELVIS_R], count=8, size=0.0018, duration=4)],
   5: [flow("medicine", [A("^Abdominal aorta$"), P("^Male internal genitalia$", [0.5, 0.6, 0.26])], count=8, size=0.002, duration=3),
       flow("urine", [BLADDER, P("^Male internal genitalia$", [0.5, 0.6, 0.26]), P("^Male internal genitalia$", [0.5, 0.3, 0.45])], count=8, size=0.0018, duration=2.8)],
 },
 "digestive/gerd": {
   0: [flow("food", [A("^Oesophagus$"), STOMACH_TOP], count=4, size=0.005, duration=3)],
   1: [flow("acid", [STOMACH_TOP, A("^Oesophagus$", end=0.35)], count=14, size=0.0022, duration=2)],
   2: [pulse(P("^Oesophagus$", [0.5, 0.03, 0.5]), "acid", 0.02, 1.2), flow("acid", [STOMACH_TOP, A("^Oesophagus$", end=0.2)], count=8, size=0.002, duration=2.2)],
   3: [grow(0.5, 1.0, 5)],
   4: [pulse(P("^Stomach$", [0.5, 0.5, 0.5]), "medicine", 0.04, 1.6), flow("food", [A("^Oesophagus$"), STOMACH_TOP], count=4, size=0.005, duration=3)],
 },
 "digestive/peptic-ulcer-disease": {
   0: [flow("food", OESO_FOOD, count=6, size=0.0045, duration=5)],
   1: [flow("bacteria", [P("^Stomach$", [0.6, 0.6, 0.6]), P("^Stomach$", [0.3, 0.3, 0.6]), P("^Duodenum$", [0.4, 0.88, 0.7])], count=14, size=0.0016, duration=3.5),
       flow("acid", [P("^Stomach$", [0.6, 0.7, 0.5]), P("^Stomach$", [0.25, 0.25, 0.6])], count=10, size=0.002, duration=2.5)],
   2: [flow("acid", [P("^Stomach$", [0.4, 0.4, 0.6]), P("^Stomach$", [0.1, 0.3, 0.5]), P("^Duodenum$", [0.4, 0.88, 0.7])], count=10, size=0.002, duration=2.2), grow(0.2, 0.55, 5)],
   3: [pulse(P("^Duodenum$", [0.4, 0.88, 0.7]), "blood", 0.025, 1.0), flow("blood", [P("^Duodenum$", [0.4, 0.88, 0.7]), A("^Duodenum$")], count=10, size=0.002, duration=3)],
   4: [pulse(P("^Stomach$", [0.4, 0.4, 0.6]), "medicine", 0.04, 1.6), grow(0.5, 0.0, 5)],
 },
 "digestive/acute-appendicitis": {
   0: [flow("food", [A("^Ascending colon$", reverse=True)], count=6, size=0.004, duration=5)],
   1: [pulse(APPX_BASE, "food", 0.012, 1.6), grow(0.05, 0.3, 4)],
   2: [pulse(P("^Vermiform appendix$", [0.55, 0.5, 0.5]), "bacteria", 0.02, 1.2), flow("immune", [A("^Superior mesenteric artery$"), P("^Vermiform appendix$", [0.55, 0.5, 0.5])], count=8, size=0.002, duration=3), grow(0.3, 0.6, 5)],
   3: [flow("pus", [APPX_TIP, P("^Jejunum$", [0.25, 0.3, 0.6]), P("^Jejunum$", [0.5, 0.2, 0.7]), P("^Jejunum$", [0.7, 0.4, 0.7])], count=12, size=0.0025, duration=3.5)],
   4: [flow("medicine", [A("^Superior mesenteric artery$"), P("^Vermiform appendix$", [0.55, 0.5, 0.5])], count=8, size=0.002, duration=2.6)],
 },
 "digestive/bowel-obstruction": {
   0: [flow("food", SMALL_BOWEL, count=8, size=0.0045, duration=6)],
   1: [flow("food", SMALL_BOWEL[:5], count=6, size=0.0045, duration=4, loop=False)],
   2: [pulse(P("^Jejunum$", [0.5, 0.55, 0.6]), "fluid", 0.06, 2.0), grow(0.3, 0.7, 5)],
   3: [grow(0.7, 1.0, 4), flow("blood", [A("^Superior mesenteric artery$"), P("^Jejunum$", [0.3, 0.3, 0.6])], count=3, size=0.002, duration=4)],
   4: [flow("food", SMALL_BOWEL, count=8, size=0.0045, duration=6)],
 },
 "digestive/crohns-disease": {
   0: [flow("food", SMALL_BOWEL, count=8, size=0.0045, duration=6)],
   1: [flow("immune", [A("^Superior mesenteric artery$"), P("^Jejunum$", [0.13, 0.23, 0.5])], count=10, size=0.002, duration=3), pulse(P("^Jejunum$", [0.13, 0.23, 0.5]), "immune", 0.03, 1.5)],
   2: [wave(["^Jejunum$", "^Ascending colon$", "^Descending colon$"], 0.8)],
   3: [grow(0.6, 1.0, 5), flow("food", SMALL_BOWEL, count=3, size=0.0045, duration=6, loop=False)],
   4: [flow("medicine", [A("^Superior mesenteric artery$"), P("^Jejunum$", [0.13, 0.23, 0.5])], count=10, size=0.002, duration=3)],
 },
 "digestive/diverticulitis": {
   0: [flow("food", LARGE_BOWEL, count=10, size=0.004, duration=7)],
   1: [grow(0.02, 0.3, 5)],
   2: [pulse(P("^Descending colon$", [0.45, 0.1, 0.55]), "bacteria", 0.02, 1.2), grow(0.25, 0.55, 5)],
   3: [flow("pus", [P("^Descending colon$", [0.4, 0.08, 0.65]), P("^Jejunum$", [0.8, 0.2, 0.7]), P("^Jejunum$", [0.6, 0.4, 0.7])], count=10, size=0.0025, duration=3.5), grow(0.7, 1.0, 4)],
   4: [med(P("^Descending colon$", [0.45, 0.1, 0.55]))],
 },
 "digestive/ulcerative-colitis": {
   0: [flow("food", LARGE_BOWEL, count=10, size=0.004, duration=7)],
   1: [pulse(P("^Colon$", [0.5, 0.3, 0.5]), "immune", 0.03, 1.5), grow(0.05, 0.3, 5)],
   2: [wave(["^Colon$", "^Descending colon$", "^Transverse colon$", "^Ascending colon$"], 0.8, cumulative=True), grow(0.3, 0.75, 5)],
   3: [flow("blood", [A("^Descending colon$"), A("^Colon$")], count=10, size=0.002, duration=3)],
   4: [flow("medicine", [A("^Abdominal aorta$", end=0.6), P("^Colon$")], count=8, size=0.0022, duration=3), grow(0.6, 0.1, 5)],
 },
 "hepatobiliary/acute-pancreatitis": {
   0: [flow("bile", BILE, count=8, size=0.0018, duration=3), flow("fluid", [P("^Pancreas$", [0.8, 0.5, 0.5]), A("^Pancreatic duct$"), DUO], count=8, size=0.0018, duration=3)],
   1: [flow("stone", [GB, GB_NECK, A("^Extrahepatic bile ducts$", end=0.9)], count=1, size=0.003, duration=4, loop=False)],
   2: [flow("fluid", [P("^Pancreas$", [0.45, 0.5, 0.5]), P("^Pancreas$", [0.6, 0.5, 0.9]), P("^Transverse colon$", [0.5, 0.5, 0.2])], count=12, size=0.002, duration=2.8), pulse(P("^Pancreas$", [0.45, 0.5, 0.5]), "immune", 0.04, 1.4), grow(0.2, 0.55, 5)],
   3: [pulse(P("^Pancreas$", [0.5, 0.4, 0.5]), "fluid", 0.08, 2.0), grow(0.6, 1.0, 5)],
   4: [flow("fluid", [A("^Superior vena cava$"), P("^Right atrium$")], count=8, size=0.002, duration=2.5), grow(0.5, 0.1, 5)],
 },
 "hepatobiliary/fatty-liver-disease": {
   0: [flow("deoxygenated", PORTAL, count=12, size=0.0022, duration=3)],
   1: [flow("plaque", PORTAL, count=16, size=0.002, duration=3), grow(0.05, 0.35, 5)],
   2: [pulse(P("^Anterior medial segment of liver \\(V\\)$"), "immune", 0.04, 1.5), grow(0.35, 0.6, 5)],
   3: [grow(0.6, 0.95, 5)],
   4: [grow(0.6, 0.05, 6)],
 },
 "hepatobiliary/gallstones-cholecystitis": {
   0: [flow("bile", [LIVER, A("^Extrahepatic bile ducts$", end=0.4), GB_NECK, GB], count=8, size=0.0018, duration=3.5), flow("bile", BILE, count=8, size=0.0018, duration=3)],
   1: [pulse(GB, "stone", 0.015, 2.0), grow(0.0, 0.3, 5)],
   2: [flow("stone", [GB, GB_NECK], count=1, size=0.005, duration=2.5, loop=False), pulse(GB_NECK, "impulse", 0.03, 0.8)],
   3: [pulse(P("^Gallbladder$"), "immune", 0.04, 1.5), pulse(P("^Gallbladder$", [0.5, 0.5, 0.6]), "bacteria", 0.02, 1.2), grow(0.45, 0.8, 5)],
   4: [flow("stone", [GB_NECK, A("^Extrahepatic bile ducts$", end=0.85)], count=1, size=0.004, duration=3.5, loop=False),
       flow("bile", [LIVER, A("^Extrahepatic bile ducts$", end=0.8)], count=8, size=0.0018, duration=2.5)],
   5: [flow("bile", [LIVER, A("^Extrahepatic bile ducts$"), DUO], count=8, size=0.0018, duration=3)],
 },
 "hepatobiliary/liver-cirrhosis": {
   0: [flow("deoxygenated", PORTAL, count=12, size=0.0022, duration=3)],
   1: [flow("virus", PORTAL, count=12, size=0.0018, duration=3.5), pulse(P("^Anterior medial segment of liver \\(V\\)$"), "immune", 0.04, 1.6)],
   2: [grow(0.15, 0.5, 5)],
   3: [flow("deoxygenated", [P("^Tributaries of hepatic portal vein$"), A("^Splenic vein$"), P("^Spleen$")], count=10, size=0.0024, duration=3),
       flow("deoxygenated", [P("^Tributaries of hepatic portal vein$"), P("^Stomach$", [0.7, 0.85, 0.5]), A("^Oesophagus$", reverse=True, end=0.3)], count=8, size=0.0022, duration=3)],
   4: [pulse(P("^Jejunum$", [0.5, 0.3, 0.6]), "fluid", 0.09, 2.5), grow(0.7, 1.0, 5)],
   5: [flow("medicine", PORTAL, count=8, size=0.0022, duration=3)],
 },
 "hepatobiliary/viral-hepatitis": {
   0: [flow("deoxygenated", PORTAL, count=12, size=0.0022, duration=3)],
   1: [flow("virus", [P("^Right atrium$"), A("^Abdominal aorta$", end=0.2), A("^Coeliac trunk$"), A("^Common hepatic artery$"), LIVER], count=12, size=0.0018, duration=4)],
   2: [flow("immune", [A("^Coeliac trunk$"), A("^Common hepatic artery$"), LIVER], count=10, size=0.002, duration=3), pulse(LIVER, "immune", 0.05, 1.8), grow(0.2, 0.45, 5)],
   3: [grow(0.45, 0.9, 6)],
   4: [flow("medicine", [A("^Coeliac trunk$"), A("^Common hepatic artery$"), LIVER], count=10, size=0.002, duration=3), grow(0.5, 0.05, 6)],
   5: [pulse(LIVER, "immune", 0.06, 2.0)],
 },
}

if __name__ == "__main__":
    apply(M)
