"""Mechanism animations for heart and vessel stories."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from motions_nervous import P, A, flow, grow, wave, pulse, apply, LCCA, LICA, LMCA1, LMCA3

LAD = "^Anterior interventricular artery"
RA, RV, LA, LV = P("^Right atrium$"), P("^Right ventricle$"), P("^Left atrium$"), P("^Left ventricle$", [0.4, 0.55, 0.5])
LV_APEX = P("^Left ventricle$", [0.6, 0.1, 0.6])
VENOUS_IN = [A("^Superior vena cava$"), RA, RV, A("^Pulmonary trunk$"), A("^Right pulmonary artery$")]
ARTERIAL_OUT = [P("^Left superior pulmonary vein$"), LA, LV, A("^Ascending aorta$"), A("^Aortic arch$"), A("^Thoracic aorta$", end=0.4)]
SA_NODE = P("^Right atrium$", [0.6, 0.9, 0.6])
CONDUCTION = wave(["^Right atrium$|^Left atrium$", "^Right ventricle$|^Left ventricle$"], 0.42)

def heart_circuit(count=10, duration=3.2, kinds=("deoxygenated", "oxygen")):
    return [flow(kinds[0], VENOUS_IN, count=count, size=0.0028, duration=duration),
            flow(kinds[1], ARTERIAL_OUT, count=count, size=0.0028, duration=duration)]

def lad_flow(end=1.0, count=10, duration=2.2, kind="blood"):
    return flow(kind, [A("^Ascending aorta$", end=0.15), A("^Left coronary artery$"), A(LAD, end=end)], count=count, size=0.0018, duration=duration)

LEG_VEINS_L = [A("^Posterior tibial veins \\(left\\)$"), A("^Popliteal vein \\(left\\)$"), A("^Femoral vein \\(left\\)$"), A("^External iliac vein \\(left\\)$"), A("^Common iliac vein \\(left\\)$"), A("^Inferior vena cava-ab$")]
LEG_ART_R = [A("^Abdominal aorta$", start=0.6), A("^Common iliac artery \\(right\\)$"), A("^External iliac artery \\(right\\)$"), A("^Femoral artery \\(right\\)$"), A("^Popliteal artery \\(right\\)$"), A("^Posterior tibial artery \\(right\\)$")]

M = {
 "cardiovascular/myocardial-infarction": {
   0: heart_circuit() + [lad_flow()],
   1: [lad_flow(end=0.35, count=8), pulse(P(LAD, [0.5, 0.75, 0.5]), "plaque", 0.012, 1.2),
       flow("clot", [A("^Left coronary artery$"), A(LAD, end=0.3)], count=1, size=0.0035, duration=2.5, loop=False)],
   2: [lad_flow(end=0.3, count=10, duration=1.6), grow(0.25, 0.5, 4)],
   3: [grow(0.4, 0.8, 5), pulse(P("^Left ventricle$", [0.6, 0.3, 0.7]), "fluid", 0.04, 1.6)],
   4: [flow("fluid", [LA, P("^Left superior pulmonary vein$"), P("^Inferior lobe of left lung$", [0.5, 0.2, 0.5])], count=10, size=0.002, duration=3)],
   5: [lad_flow(count=12), flow("medicine", [A("^Femoral artery \\(right\\)$", reverse=True), A("^Abdominal aorta$"), A("^Thoracic aorta$"), A("^Aortic arch$"), A("^Ascending aorta$", end=0.15), A("^Left coronary artery$"), A(LAD, end=0.3)], count=3, size=0.0025, duration=5)],
 },
 "cardiovascular/coronary-artery-disease": {
   0: [lad_flow(), flow("blood", [A("^Ascending aorta$", end=0.15), A("^Right coronary artery$")], count=8, size=0.0018, duration=2.2)],
   1: [flow("plaque", [A("^Ascending aorta$", end=0.15), A("^Left coronary artery$"), A(LAD, end=0.4)], count=10, size=0.0016, duration=3), grow(0.1, 0.4, 5)],
   2: [lad_flow(count=4, duration=3.5)],
   3: heart_circuit(count=10, duration=2) + [lad_flow(count=3, duration=3.5), pulse(P("^Left ventricle$", [0.6, 0.3, 0.7]), "impulse", 0.035, 0.9)],
   4: [flow("clot", [A("^Left coronary artery$"), A(LAD, end=0.4)], count=1, size=0.0035, duration=2.5, loop=False), grow(0.7, 1.0, 4)],
   5: [lad_flow(count=12), flow("medicine", [A("^Ascending aorta$", end=0.15), A("^Left coronary artery$"), A(LAD, end=0.5)], count=8, size=0.002, duration=2.5)],
 },
 "cardiovascular/atrial-fibrillation": {
   0: [pulse(SA_NODE, "impulse", 0.03, 0.85), CONDUCTION] + heart_circuit(count=8),
   1: [flow("impulse", [P("^Left atrium$", [0.2, 0.8, 0.5]), P("^Left atrium$", [0.8, 0.6, 0.7]), P("^Left atrium$", [0.4, 0.2, 0.4]), P("^Left atrium$", [0.7, 0.9, 0.3]), P("^Left atrium$", [0.2, 0.4, 0.8])], count=9, size=0.0022, duration=0.9),
       flow("impulse", [P("^Right atrium$", [0.6, 0.9, 0.6]), P("^Right atrium$", [0.3, 0.4, 0.7]), P("^Right atrium$", [0.8, 0.2, 0.4]), P("^Right atrium$", [0.2, 0.7, 0.3])], count=7, size=0.0022, duration=0.8)],
   2: [flow("impulse", [P("^Left atrium$", [0.2, 0.8, 0.5]), P("^Left atrium$", [0.8, 0.6, 0.7]), P("^Left atrium$", [0.4, 0.2, 0.4])], count=8, size=0.0022, duration=0.7),
       wave(["^Right ventricle$|^Left ventricle$", "^Right atrium$", "^Right ventricle$|^Left ventricle$", "^Left atrium$", "^Right atrium$"], 0.27)],
   3: [flow("blood", [P("^Left atrium$", [0.5, 0.5, 0.5]), P("^Left atrium$", [0.85, 0.7, 0.8])], count=6, size=0.0022, duration=3), grow(0.55, 0.85, 4)],
   4: [flow("clot", [P("^Left atrium$", [0.85, 0.7, 0.8]), LV, A("^Ascending aorta$"), A("^Aortic arch$", end=0.5), A(LCCA), A(LICA), A(LMCA1), A(LMCA3, end=0.4)], count=1, size=0.004, duration=5, loop=False)],
   5: [pulse(SA_NODE, "impulse", 0.03, 0.85), CONDUCTION, flow("medicine", [A("^Superior vena cava$"), RA, P("^Left atrium$")], count=8, size=0.002, duration=3)],
 },
 "cardiovascular/heart-failure": {
   0: heart_circuit(),
   1: heart_circuit(count=6, duration=4.2) + [grow(0.1, 0.5, 5)],
   2: [flow("oxygen", ARTERIAL_OUT, count=4, size=0.0028, duration=4.5)],
   3: [flow("fluid", [LA, P("^Left superior pulmonary vein$"), P("^Inferior lobe of left lung$", [0.5, 0.1, 0.5])], count=10, size=0.002, duration=3),
       flow("fluid", [A("^Inferior vena cava-th$"), A("^Inferior vena cava-ab$"), A("^Common iliac vein \\(left\\)$"), A("^External iliac vein \\(left\\)$"), A("^Femoral vein \\(left\\)$"), A("^Popliteal vein \\(left\\)$")], count=10, size=0.0022, duration=4)],
   4: heart_circuit(count=8, duration=3.5) + [flow("medicine", [A("^Superior vena cava$"), RA, RV], count=6, size=0.002, duration=3)],
 },
 "cardiovascular/hypertensive-heart-disease": {
   0: [flow("blood", ARTERIAL_OUT, count=14, size=0.0028, duration=1.8), pulse(P("^Ascending aorta$"), "blood", 0.03, 0.8)],
   1: [flow("oxygen", ARTERIAL_OUT, count=10, size=0.0028, duration=2.4), grow(0.1, 0.5, 5)],
   2: [flow("blood", [P("^Left superior pulmonary vein$"), LA], count=8, size=0.0024, duration=3.5)],
   4: [flow("medicine", ARTERIAL_OUT, count=8, size=0.0022, duration=3)],
 },
 "cardiovascular/hypertrophic-cardiomyopathy": {
   0: heart_circuit(count=8),
   1: [grow(0.05, 0.5, 5)],
   2: [flow("oxygen", [LA, LV, P("^Non-coronary leaflet$"), A("^Ascending aorta$")], count=5, size=0.0026, duration=3.2), pulse(P("^Non-coronary leaflet$"), "blood", 0.02, 0.9)],
   3: [flow("impulse", [P("^Left ventricle$", [0.2, 0.6, 0.6]), P("^Left ventricle$", [0.5, 0.3, 0.7]), P("^Left ventricle$", [0.3, 0.5, 0.4])], count=6, duration=0.8)],
 },
 "cardiovascular/aortic-stenosis": {
   0: [flow("oxygen", [LA, LV, P("^Non-coronary leaflet$"), A("^Ascending aorta$"), A("^Aortic arch$")], count=12, size=0.0026, duration=2.5)],
   1: [flow("plaque", [P("^Ascending aorta$", [0.5, 0.0, 0.5]), P("^Non-coronary leaflet$")], count=8, size=0.0016, duration=3), grow(0.1, 0.5, 5)],
   2: [flow("oxygen", [LA, LV, P("^Non-coronary leaflet$"), A("^Ascending aorta$"), A("^Aortic arch$")], count=5, size=0.0022, duration=1.4), pulse(P("^Non-coronary leaflet$"), "blood", 0.025, 0.8)],
   4: [flow("oxygen", [LA, LV, P("^Non-coronary leaflet$"), A("^Ascending aorta$"), A("^Aortic arch$")], count=12, size=0.0026, duration=2.5)],
 },
 "cardiovascular/mitral-regurgitation": {
   0: [flow("oxygen", [P("^Left superior pulmonary vein$"), LA, P("^Posterior leaflet of left atrioventricular valve$"), LV, A("^Ascending aorta$")], count=10, size=0.0026, duration=3)],
   1: [flow("oxygen", [LV, P("^Posterior leaflet of left atrioventricular valve$"), LA], count=8, size=0.0024, duration=1.2),
       flow("oxygen", [LV, A("^Ascending aorta$")], count=6, size=0.0024, duration=1.6)],
   2: [grow(0.3, 0.7, 5)],
   3: [flow("fluid", [LA, P("^Left superior pulmonary vein$"), P("^Inferior lobe of left lung$", [0.5, 0.2, 0.5])], count=10, size=0.002, duration=3)],
   4: [flow("oxygen", [P("^Left superior pulmonary vein$"), LA, P("^Posterior leaflet of left atrioventricular valve$"), LV, A("^Ascending aorta$")], count=10, size=0.0026, duration=3)],
 },
 "cardiovascular/infective-endocarditis": {
   1: [flow("bacteria", [A("^Superior vena cava$"), RA, RV, A("^Pulmonary trunk$"), P("^Left superior pulmonary vein$"), LA, P("^Posterior leaflet of left atrioventricular valve$")], count=10, size=0.0018, duration=4)],
   2: [pulse(P("^Posterior leaflet of left atrioventricular valve$"), "bacteria", 0.02, 1.4), grow(0.2, 0.6, 5)],
   3: [flow("clot", [P("^Posterior leaflet of left atrioventricular valve$"), LV, A("^Ascending aorta$"), A("^Aortic arch$", end=0.5), A(LCCA), A(LICA), A(LMCA1)], count=2, size=0.003, duration=5),
       flow("clot", [P("^Posterior leaflet of left atrioventricular valve$"), LV, A("^Ascending aorta$"), A("^Aortic arch$"), A("^Thoracic aorta$"), A("^Abdominal aorta$", end=0.3), P("^Spleen$")], count=2, size=0.003, duration=5)],
   4: [flow("medicine", [A("^Superior vena cava$"), RA, RV, A("^Pulmonary trunk$"), P("^Left superior pulmonary vein$"), LA, P("^Posterior leaflet of left atrioventricular valve$")], count=10, size=0.002, duration=4)],
 },
 "cardiovascular/pericarditis": {
   0: heart_circuit(count=8),
   1: [pulse(P("^Right ventricle$", [0.5, 0.5, 0.95]), "immune", 0.05, 1.6)],
   2: [pulse(P("^Left ventricle$", [0.4, 0.0, 0.45]), "fluid", 0.05, 2.0), grow(0.4, 0.75, 5)],
   3: [pulse(P("^Left ventricle$", [0.5, 0.5, 0.5]), "fluid", 0.08, 1.4), flow("deoxygenated", VENOUS_IN, count=4, size=0.0026, duration=4.5)],
 },
 "cardiovascular/aortic-dissection": {
   0: [flow("oxygen", [LV, A("^Ascending aorta$"), A("^Aortic arch$"), A("^Thoracic aorta$"), A("^Abdominal aorta$")], count=14, size=0.0028, duration=3)],
   1: [pulse(P("^Ascending aorta$", [0.5, 0.5, 0.6]), "blood", 0.025, 0.8)],
   2: [flow("blood", [P("^Ascending aorta$", [0.6, 0.5, 0.7]), A("^Aortic arch$"), A("^Thoracic aorta$"), A("^Abdominal aorta$", end=0.5)], count=10, size=0.0026, duration=3), grow(0.2, 0.8, 5)],
   4: [flow("medicine", [A("^Superior vena cava$"), RA], count=6, size=0.002, duration=2.5)],
 },
 "cardiovascular/abdominal-aortic-aneurysm": {
   0: [flow("oxygen", [A("^Thoracic aorta$", start=0.6), A("^Abdominal aorta$"), A("^Common iliac artery \\(left\\)$")], count=12, size=0.003, duration=2.5)],
   1: [grow(0.05, 0.35, 5)],
   2: [grow(0.3, 0.75, 6), flow("oxygen", [A("^Abdominal aorta$"), A("^Common iliac artery \\(left\\)$")], count=8, size=0.003, duration=3.5)],
   3: [pulse(P("^Abdominal aorta$", [0.5, 0.35, 0.6]), "blood", 0.05, 0.85)],
   4: [pulse(P("^Abdominal aorta$", [0.6, 0.35, 0.4]), "blood", 0.09, 1.3), flow("blood", [P("^Abdominal aorta$", [0.6, 0.35, 0.4]), P("^Vertebra L3$", [0.8, 0.5, 0.95])], count=12, size=0.003, duration=1.6)],
 },
 "cardiovascular/carotid-artery-stenosis": {
   0: [flow("blood", [A(LCCA), A(LICA), A(LMCA1), A(LMCA3)], count=16, size=0.0022, duration=2.6)],
   1: [flow("plaque", [A(LCCA), A(LICA, end=0.2)], count=10, size=0.0016, duration=3), grow(0.2, 0.6, 5)],
   2: [flow("clot", [A(LCCA, start=0.6), A(LICA), A(LMCA1), A(LMCA3, end=0.5)], count=1, size=0.0035, duration=3.5)],
   3: [flow("clot", [A(LCCA, start=0.6), A(LICA), A(LMCA1), A(LMCA3, end=0.4)], count=1, size=0.0035, duration=3.5, loop=False), grow(0.8, 1.0, 3)],
   4: [flow("blood", [A(LCCA), A(LICA), A(LMCA1), A(LMCA3)], count=14, size=0.0022, duration=2.6)],
 },
 "cardiovascular/peripheral-artery-disease": {
   0: [flow("oxygen", LEG_ART_R, count=14, size=0.0024, duration=3)],
   1: [flow("plaque", LEG_ART_R[2:5], count=10, size=0.0016, duration=3.5), grow(0.1, 0.4, 5)],
   2: [flow("oxygen", LEG_ART_R, count=4, size=0.0022, duration=4.5), pulse(P("^Soleus muscle \\(right\\)$"), "impulse", 0.04, 1.0)],
   3: [flow("oxygen", LEG_ART_R[:5], count=3, size=0.0022, duration=4.5), grow(0.7, 1.0, 4)],
   4: [flow("oxygen", LEG_ART_R, count=12, size=0.0024, duration=3)],
 },
 "cardiovascular/deep-vein-thrombosis": {
   0: [flow("deoxygenated", LEG_VEINS_L, count=14, size=0.0026, duration=4)],
   1: [flow("deoxygenated", LEG_VEINS_L[:2], count=6, size=0.0024, duration=5), pulse(P("^Fibular veins \\(left\\)$", [0.5, 0.6, 0.5]), "clot", 0.015, 1.8), grow(0.05, 0.3, 5)],
   2: [grow(0.3, 0.75, 5)],
   3: [flow("clot", [P("^Popliteal vein \\(left\\)$")] + LEG_VEINS_L[2:] + [A("^Inferior vena cava-th$"), RA, RV, A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), A("^Inferior lobar artery of right lung$")], count=1, size=0.005, duration=6, loop=False)],
   4: [flow("medicine", LEG_VEINS_L, count=8, size=0.0022, duration=4), grow(0.6, 0.2, 5)],
   5: [flow("deoxygenated", LEG_VEINS_L, count=14, size=0.0026, duration=3)],
 },
 "cardiovascular/varicose-veins": {
   0: [flow("deoxygenated", [A("^Great saphenous vein \\(left\\)$", reverse=True), A("^Femoral vein \\(left\\)$")], count=12, size=0.0024, duration=4)],
   1: [flow("deoxygenated", [A("^Great saphenous vein \\(left\\)$", start=0.0, end=0.6)], count=10, size=0.0024, duration=2.5)],
   2: [grow(0.3, 0.7, 5)],
   4: [flow("deoxygenated", [A("^Great saphenous vein \\(left\\)$", reverse=True), A("^Femoral vein \\(left\\)$")], count=12, size=0.0024, duration=4)],
 },
}

if __name__ == "__main__":
    apply(M)
