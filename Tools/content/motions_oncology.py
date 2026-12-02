"""Mechanism animations for the cancer stories: growth, lymphatic and blood-borne spread, local effects."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from motions_nervous import P, A, flow, grow, wave, pulse, apply, LCCA, LICA, LMCA1

def S(station):
    return {"station": station}

LIVER = P("segment of liver")
AORTA_UP = [P("^Left atrium$"), P("^Left ventricle$", [0.4, 0.6, 0.5]), A("^Ascending aorta$"), A("^Aortic arch$")]
TO_LUNGS = [P("^Right atrium$"), P("^Right ventricle$"), A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), P("^Inferior lobe of right lung$")]

def lymph(origin, *stations, count=6, duration=4):
    return flow("cells", [origin] + [S(s) for s in stations], count=count, size=0.0026, duration=duration)

def blood_spread(path, count=4, duration=5):
    return flow("cells", path, count=count, size=0.0028, duration=duration)

LUNG_T = P("^Superior lobe of right lung$", [0.38, 0.62, 0.58])
COLON_T = P("^Colon$", [0.5, 0.75, 0.55])
OESO_T = P("^Oesophagus$", [0.5, 0.3, 0.5])
STOM_T = P("^Stomach$", [0.25, 0.25, 0.6])
LIVER_T = P("^Posterior medial segment of liver \\(VIII\\)$", [0.4, 0.45, 0.55])
PANC_T = P("^Pancreas$", [0.12, 0.4, 0.55])
CERV_T = P("^Cervix of uterus$", [0.5, 0.45, 0.6])
OVARY_T = P("^Ovary \\(right\\)$")
BLADDER_T = P("^Urinary bladder$", [0.18, 0.4, 0.4])
KIDNEY_T = P("^Kidney \\(right\\)$", [0.4, 0.72, 0.5])
PROST_T = P("^Male internal genitalia$", [0.58, 0.6, 0.15])
THY_T = P("^Thyroid gland$", [0.25, 0.45, 0.65])
PIT = P("^Hyposphysis$", [0.5, 0.65, 0.5])
ADR_T = P("^Suprarenal gland \\(left\\)$", [0.5, 0.45, 0.5])
MEDICINE_ART = lambda target: flow("medicine", [A("^Abdominal aorta$", end=0.25), target], count=8, size=0.0022, duration=2.5)

M = {
 "respiratory/lung-cancer": {
   0: [flow("air", [A("^Trachea$"), A("^Right main bronchus$"), A("^Right superior lobar bronchus$"), LUNG_T], count=12, size=0.0025, duration=2.2),
       flow("air", [A("^Trachea$"), A("^Left main bronchus$"), A("^Left inferior lobar bronchus$")], count=8, size=0.0025, duration=2.2)],
   1: [flow("smoke", [A("^Trachea$"), A("^Right main bronchus$"), A("^Right superior lobar bronchus$"), LUNG_T], count=14, size=0.0028, duration=2.6),
       pulse(LUNG_T, "cells", 0.02, 1.6), grow(0.0, 0.15, 4)],
   2: [grow(0.1, 0.5, 5)],
   3: [lymph(LUNG_T, "hilar-right", "subcarinal", "paratracheal", "supraclavicular-right", count=6, duration=5), grow(0.45, 0.8, 5)],
   4: [blood_spread([LUNG_T, P("^Right superior pulmonary vein$")] + AORTA_UP + [A(LCCA), A(LICA), P("^Frontal lobe$", [0.7, 0.5, 0.6])], count=3, duration=6),
       blood_spread([LUNG_T, P("^Right superior pulmonary vein$")] + AORTA_UP + [A("^Thoracic aorta$"), A("^Abdominal aorta$", end=0.3), P("^Suprarenal gland \\(left\\)$")], count=3, duration=6),
       blood_spread([LUNG_T, P("^Right superior pulmonary vein$")] + AORTA_UP + [A("^Thoracic aorta$"), P("^Vertebra T12$")], count=3, duration=6)],
   5: [flow("medicine", [A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), LUNG_T], count=10, size=0.0022, duration=2.4), grow(0.5, 0.1, 5)],
 },
 "digestive/colorectal-cancer": {
   0: [flow("food", [A("^Ascending colon$"), A("^Transverse colon$"), A("^Descending colon$")], count=10, size=0.004, duration=7)],
   1: [grow(0.0, 0.3, 5)],
   2: [flow("food", [A("^Ascending colon$"), A("^Transverse colon$"), COLON_T], count=8, size=0.004, duration=6), grow(0.3, 0.55, 5)],
   3: [lymph(COLON_T, "mesenteric", "para-aortic"),
       blood_spread([COLON_T, A("^Superior mesenteric vein$"), LIVER], count=5, duration=4)],
   4: [MEDICINE_ART(COLON_T)],
 },
 "digestive/oesophageal-cancer": {
   0: [flow("food", [A("^Oesophagus$"), P("^Stomach$", [0.6, 0.7, 0.5])], count=4, size=0.005, duration=3)],
   1: [flow("acid", [P("^Stomach$", [0.7, 0.85, 0.5]), A("^Oesophagus$", end=0.45)], count=12, size=0.0022, duration=2.2), grow(0.0, 0.12, 4)],
   2: [flow("food", [A("^Oesophagus$", end=0.62)], count=2, size=0.006, duration=3, loop=False), grow(0.25, 0.55, 5)],
   3: [lymph(OESO_T, "subcarinal", "paratracheal", "supraclavicular-left"),
       blood_spread([OESO_T, A("^Azygos vein$"), A("^Superior vena cava$")] + TO_LUNGS, count=3, duration=5)],
   4: [flow("food", [A("^Oesophagus$"), P("^Stomach$", [0.6, 0.7, 0.5])], count=4, size=0.005, duration=3.5)],
 },
 "digestive/stomach-cancer": {
   0: [flow("food", [A("^Oesophagus$", start=0.5), P("^Stomach$", [0.7, 0.8, 0.5]), P("^Stomach$", [0.45, 0.35, 0.6]), P("^Stomach$", [0.15, 0.3, 0.5]), A("^Duodenum$")], count=6, size=0.0045, duration=5)],
   1: [flow("bacteria", [P("^Stomach$", [0.7, 0.75, 0.6]), P("^Stomach$", [0.45, 0.4, 0.65]), STOM_T], count=14, size=0.0018, duration=4), pulse(STOM_T, "immune", 0.035, 1.8)],
   2: [grow(0.05, 0.45, 5)],
   3: [lymph(STOM_T, "porta-hepatis", "para-aortic", "supraclavicular-left", count=6, duration=5),
       blood_spread([STOM_T, P("^Splenic vein$"), LIVER], count=4, duration=4)],
   4: [MEDICINE_ART(STOM_T)],
 },
 "hepatobiliary/liver-cancer": {
   0: [flow("deoxygenated", [A("^Superior mesenteric vein$"), A("^Tributaries of hepatic portal vein$"), LIVER], count=14, size=0.0022, duration=3)],
   1: [flow("virus", [A("^Superior mesenteric vein$"), LIVER, LIVER_T], count=12, size=0.0018, duration=3.5), pulse(LIVER_T, "immune", 0.04, 1.8)],
   2: [grow(0.05, 0.45, 5)],
   3: [flow("cells", [LIVER_T, P("^Left anterior lateral segment of liver \\(III\\)$")], count=5, size=0.0028, duration=3.5), grow(0.4, 0.85, 5)],
   5: [flow("medicine", [A("^Abdominal aorta$", end=0.15), A("^Coeliac trunk$"), A("^Common hepatic artery$"), LIVER_T], count=10, size=0.0022, duration=2.5), grow(0.6, 0.15, 5)],
 },
 "hepatobiliary/pancreatic-cancer": {
   0: [flow("fluid", [P("^Pancreas$", [0.8, 0.5, 0.5]), P("^Pancreas$", [0.3, 0.45, 0.5]), P("^Duodenum$", [0.7, 0.5, 0.6])], count=10, size=0.0018, duration=3),
       flow("bile", [P("^Gallbladder$"), A("^Extrahepatic bile ducts$"), P("^Duodenum$", [0.7, 0.5, 0.6])], count=10, size=0.0018, duration=3)],
   1: [grow(0.02, 0.3, 5)],
   2: [flow("bile", [P("^Gallbladder$"), A("^Extrahepatic bile ducts$", end=0.75)], count=10, size=0.002, duration=2.5),
       pulse(P("^Extrahepatic bile ducts$", [0.5, 0.25, 0.5]), "bile", 0.025, 1.5)],
   3: [lymph(PANC_T, "porta-hepatis", "para-aortic", "mesenteric"),
       blood_spread([PANC_T, A("^Superior mesenteric vein$"), LIVER], count=5, duration=4)],
   5: [MEDICINE_ART(PANC_T)],
 },
 "reproductive/cervical-cancer": {
   1: [flow("virus", [P("^Vagina$", [0.5, 0.2, 0.6]), CERV_T], count=12, size=0.0016, duration=3), pulse(CERV_T, "immune", 0.02, 1.8)],
   2: [grow(0.05, 0.4, 5)],
   3: [lymph(CERV_T, "iliac-right", "para-aortic"), lymph(CERV_T, "iliac-left", "para-aortic"), grow(0.4, 0.9, 5)],
   4: [flow("medicine", [A("^Abdominal aorta$"), CERV_T], count=8, size=0.0022, duration=3)],
   5: [pulse(CERV_T, "immune", 0.04, 1.6)],
 },
 "reproductive/ovarian-cancer": {
   1: [grow(0.05, 0.3, 5)],
   2: [grow(0.3, 0.6, 5)],
   3: [flow("cells", [OVARY_T, P("^Mesocolon$"), P("^Transverse colon$"), LIVER], count=8, size=0.0028, duration=5),
       pulse(P("^Jejunum$"), "fluid", 0.08, 2.5)],
   4: [flow("medicine", [A("^Abdominal aorta$"), OVARY_T], count=8, size=0.0022, duration=3)],
 },
 "urinary/bladder-cancer": {
   0: [flow("urine", [A("^Ureter \\(left\\)$"), P("^Urinary bladder$")], count=8, size=0.0018, duration=3),
       flow("urine", [A("^Ureter \\(right\\)$"), P("^Urinary bladder$")], count=8, size=0.0018, duration=3)],
   1: [flow("smoke", [A("^Ureter \\(right\\)$"), BLADDER_T], count=10, size=0.002, duration=3), flow("smoke", [A("^Ureter \\(left\\)$"), P("^Urinary bladder$")], count=8, size=0.002, duration=3)],
   2: [grow(0.03, 0.3, 5)],
   3: [lymph(BLADDER_T, "iliac-right", "para-aortic"), grow(0.4, 0.9, 5)],
   4: [flow("blood", [BLADDER_T, P("^Urinary bladder$", [0.45, 0.2, 0.5]), P("^Urinary bladder$", [0.5, 0.0, 0.55])], count=10, size=0.002, duration=2.5)],
   5: [flow("medicine", [P("^Urinary bladder$", [0.5, 0.0, 0.55]), P("^Urinary bladder$", [0.5, 0.5, 0.5]), BLADDER_T], count=10, size=0.0022, duration=3)],
 },
 "urinary/kidney-cancer": {
   0: [flow("blood", [A("^Right renal artery$"), P("^Kidney \\(right\\)$"), A("^Right renal vein$"), A("^Inferior vena cava-ab$")], count=12, size=0.0022, duration=3),
       flow("urine", [P("^Kidney \\(right\\)$"), A("^Ureter \\(right\\)$")], count=8, size=0.0018, duration=4)],
   2: [grow(0.05, 0.45, 5)],
   3: [blood_spread([KIDNEY_T, A("^Right renal vein$"), A("^Inferior vena cava-ab$")], count=5, duration=4), grow(0.45, 0.8, 5)],
   4: [blood_spread([KIDNEY_T, A("^Right renal vein$"), A("^Inferior vena cava-ab$"), A("^Inferior vena cava-th$")] + TO_LUNGS, count=4, duration=6),
       lymph(KIDNEY_T, "para-aortic")],
   5: [flow("medicine", [A("^Right renal artery$"), KIDNEY_T], count=8, size=0.0022, duration=2.4), grow(0.6, 0.1, 5)],
 },
 "urinary/prostate-cancer": {
   0: [flow("urine", [P("^Urinary bladder$"), P("^Male internal genitalia$", [0.5, 0.62, 0.15]), P("^Male internal genitalia$", [0.5, 0.35, 0.3])], count=8, size=0.0018, duration=3)],
   2: [grow(0.02, 0.3, 5)],
   3: [lymph(PROST_T, "iliac-left", "para-aortic"),
       flow("cells", [PROST_T, P("^Sacrum$"), P("^Vertebra L5$"), P("^Vertebra L3$"), P("^Vertebra L1$"), P("^Vertebra T12$")], count=6, size=0.0028, duration=6)],
   5: [flow("medicine", [A("^Abdominal aorta$"), PROST_T], count=8, size=0.0022, duration=3)],
 },
 "endocrine/thyroid-nodule-cancer": {
   0: [flow("hormone", [THY_T, P("^Superior vena cava$"), P("^Right atrium$")], count=10, size=0.0018, duration=3)],
   1: [grow(0.0, 0.2, 4)],
   2: [grow(0.2, 0.5, 5)],
   3: [lymph(THY_T, "neck-right", "supraclavicular-right", "paratracheal"), grow(0.6, 0.95, 5)],
   5: [flow("medicine", [P("^Aortic arch$"), A("^Right common carotid artery$"), THY_T], count=10, size=0.002, duration=2.4)],
 },
 "endocrine/pituitary-adenoma": {
   0: [flow("hormone", [PIT, A("^Internal jugular vein \\(left\\)$"), P("^Superior vena cava$")], count=10, size=0.0018, duration=3.2)],
   1: [grow(0.02, 0.3, 5)],
   2: [flow("hormone", [PIT, A("^Internal jugular vein \\(left\\)$"), P("^Superior vena cava$")], count=24, size=0.0018, duration=2.2)],
   3: [pulse(P("^Hyposphysis$", [0.5, 1.0, 0.5]), "fluid", 0.03, 1.8), grow(0.5, 0.9, 5)],
   4: [grow(0.8, 0.15, 5)],
 },
 "endocrine/cushings-syndrome": {
   0: [flow("hormone", [ADR_T, A("^Left renal vein$"), A("^Inferior vena cava-ab$")], count=8, size=0.0018, duration=3)],
   1: [flow("hormone", [ADR_T, A("^Left renal vein$"), A("^Inferior vena cava-ab$"), A("^Inferior vena cava-th$")], count=24, size=0.0018, duration=2.4), grow(0.1, 0.45, 5)],
 },
}

if __name__ == "__main__":
    apply(M)

MARROW = P("^Femur \\(right\\)$", [0.5, 0.7, 0.5])
MARROW_OUT = [MARROW, A("^Inferior vena cava-ab$"), A("^Inferior vena cava-th$"), P("^Right atrium$")]
M2 = {
 "blood/leukaemia": {
   0: [flow("blood", MARROW_OUT, count=14, size=0.0022, duration=4), flow("immune", MARROW_OUT, count=5, size=0.0024, duration=4)],
   1: [pulse(MARROW, "cells", 0.03, 1.4), flow("cells", MARROW_OUT, count=14, size=0.0026, duration=4), grow(0.1, 0.4, 5)],
   2: [flow("cells", MARROW_OUT, count=20, size=0.0026, duration=4), flow("blood", MARROW_OUT, count=3, size=0.0022, duration=4)],
   3: [flow("cells", [A("^Abdominal aorta$", end=0.25), A("^Coeliac trunk$"), P("^Spleen$")], count=10, size=0.0026, duration=3), grow(0.45, 0.85, 5)],
   4: [flow("medicine", [P("^Right atrium$"), A("^Abdominal aorta$"), MARROW], count=10, size=0.0022, duration=4), grow(0.7, 0.15, 5)],
 },
 "blood/lymphoma": {
   0: [flow("immune", [S("inguinal-right"), S("iliac-right"), S("para-aortic"), P("^Thoracic aorta$"), S("paratracheal"), S("supraclavicular-left")], count=12, size=0.0022, duration=6)],
   1: [pulse(S("neck-right"), "cells", 0.03, 1.4), grow(0.0, 0.3, 5)],
   2: [lymph(S("neck-right"), "supraclavicular-right", "paratracheal", "axillary-right", count=8, duration=5), grow(0.3, 0.6, 5)],
   3: [lymph(S("paratracheal"), "subcarinal", "para-aortic", "mesenteric", count=8, duration=5),
       flow("cells", [S("para-aortic"), P("^Spleen$")], count=6, size=0.0026, duration=3), grow(0.6, 1.0, 5)],
   4: [pulse(S("neck-right"), "medicine", 0.04, 1.4), grow(0.8, 0.1, 5)],
 },
}

if __name__ == "__main__":
    apply(M2)
