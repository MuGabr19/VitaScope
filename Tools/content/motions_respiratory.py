"""Mechanism animations for the respiratory stories."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from motions_nervous import P, A, flow, grow, wave, pulse, apply
from motions_cardio import RA, RV, VENOUS_IN, LEG_VEINS_L

RUL, RLL, RML = P("^Superior lobe of right lung$"), P("^Inferior lobe of right lung$"), P("^Middle lobe of right lung$")
LUL, LLL = P("^Superior lobe of left lung$"), P("^Inferior lobe of left lung$")
AIR_R = [A("^Trachea$"), A("^Right main bronchus$"), A("^Right inferior lobar bronchus$"), P("^Inferior lobe of right lung$", [0.4, 0.3, 0.5])]
AIR_L = [A("^Trachea$"), A("^Left main bronchus$"), A("^Left inferior lobar bronchus$"), P("^Inferior lobe of left lung$", [0.6, 0.3, 0.5])]
AIR_RUL = [A("^Trachea$"), A("^Right main bronchus$"), A("^Right superior lobar bronchus$"), P("^Superior lobe of right lung$", [0.45, 0.7, 0.45])]

def air(count=10, duration=2.2, kind="air"):
    return [flow(kind, AIR_R, count=count, size=0.0025, duration=duration), flow(kind, AIR_L, count=count, size=0.0025, duration=duration)]

def mucus(at, count=8):
    return flow("pus", [at, A("^Right main bronchus$", reverse=True), A("^Trachea$", reverse=True)], count=count, size=0.0025, duration=3.5)

PULM_ART = [A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), A("^Inferior lobar artery of right lung$")]

M = {
 "respiratory/pneumonia": {
   0: air(),
   1: [flow("bacteria", AIR_R, count=12, size=0.0018, duration=2.6)],
   2: [pulse(P("^Inferior lobe of right lung$", [0.35, 0.3, 0.5]), "immune", 0.04, 1.5), flow("immune", [A("^Right pulmonary artery$"), P("^Inferior lobe of right lung$", [0.35, 0.3, 0.5])], count=8, size=0.002, duration=3), grow(0.2, 0.55, 5)],
   3: [grow(0.55, 1.0, 5), flow("air", AIR_R[:3], count=4, size=0.0025, duration=3)],
   5: [flow("medicine", PULM_ART, count=10, size=0.002, duration=2.5), grow(0.6, 0.1, 5)],
 },
 "respiratory/covid-19-pneumonia": {
   0: air(),
   1: air(count=10, kind="virus"),
   2: [wave(["^Inferior lobe of (right|left) lung$", "^Middle lobe of right lung$", "^Superior lobe of (right|left) lung$"], 0.9, cumulative=True), grow(0.15, 0.55, 5)],
   3: [grow(0.55, 1.0, 5), flow("oxygen", [P("^Left superior pulmonary vein$"), P("^Left atrium$")], count=3, size=0.0026, duration=3)],
   5: [flow("medicine", PULM_ART, count=10, size=0.002, duration=2.5), flow("air", AIR_R, count=14, size=0.0025, duration=1.6)],
 },
 "respiratory/acute-bronchitis": {
   0: air(),
   1: air(count=10, kind="virus"),
   2: [pulse(P("^Right main bronchus$"), "immune", 0.03, 1.4), mucus(P("^Right inferior lobar bronchus$"))],
   3: [mucus(P("^Right inferior lobar bronchus$"), 12)],
   4: air(),
 },
 "respiratory/asthma": {
   0: air(),
   1: [flow("protein", [A("^Trachea$"), A("^Right main bronchus$")], count=12, size=0.0016, duration=2.6), pulse(P("^Right main bronchus$"), "immune", 0.03, 1.4)],
   2: air(count=4, duration=3.5) + [grow(0.3, 0.7, 4), wave(["^Trachea$", "^(Right|Left) main bronchus$", "lobar bronchus", "segmental bronchus"], 0.5)],
   3: air(count=2, duration=4.5),
   4: [flow("medicine", AIR_R, count=12, size=0.0022, duration=2), flow("medicine", AIR_L, count=12, size=0.0022, duration=2), grow(0.7, 0.05, 5)],
 },
 "respiratory/copd": {
   0: air(),
   1: air(count=12, duration=2.6, kind="smoke") + [grow(0.05, 0.3, 5)],
   2: [grow(0.3, 0.7, 5)],
   3: [flow("air", AIR_RUL, count=10, size=0.0025, duration=2.2), pulse(P("^Superior lobe of right lung$", [0.5, 0.8, 0.5]), "air", 0.04, 2.2)],
   5: [flow("medicine", AIR_RUL, count=12, size=0.0022, duration=2.2), flow("oxygen", [A("^Trachea$"), A("^Left main bronchus$")], count=8, size=0.0024, duration=2)],
 },
 "respiratory/bronchiectasis": {
   0: air() + [flow("pus", [A("^Right inferior lobar bronchus$", reverse=True), A("^Trachea$", reverse=True)], count=3, size=0.002, duration=4)],
   1: [pulse(P("^Right inferior lobar bronchus$"), "bacteria", 0.025, 1.4)],
   2: [grow(0.3, 0.7, 5)],
   3: [flow("bacteria", AIR_R, count=10, size=0.0018, duration=3), mucus(P("^Right inferior lobar bronchus$"), 10), pulse(P("^Inferior lobe of right lung$", [0.4, 0.25, 0.5]), "immune", 0.04, 1.4)],
   4: [mucus(P("^Right inferior lobar bronchus$"), 14)],
 },
 "respiratory/lung-abscess": {
   1: [flow("bacteria", AIR_R, count=12, size=0.0018, duration=2.6)],
   2: [pulse(P("^Inferior lobe of right lung$", [0.45, 0.75, 0.2]), "pus", 0.03, 1.6), grow(0.35, 0.75, 5)],
   4: [flow("medicine", PULM_ART, count=10, size=0.002, duration=2.5), mucus(P("^Inferior lobe of right lung$", [0.45, 0.75, 0.2]))],
 },
 "respiratory/pleural-effusion": {
   0: air(),
   1: [flow("fluid", [P("^Left superior pulmonary vein$"), P("^Inferior lobe of left lung$", [0.6, 0.05, 0.5])], count=10, size=0.002, duration=3)],
   2: [pulse(P("^Inferior lobe of left lung$", [0.6, 0.0, 0.5]), "fluid", 0.05, 2.2), grow(0.3, 0.6, 5)],
   3: [grow(0.6, 1.0, 5)],
   4: [flow("fluid", [P("^Inferior lobe of left lung$", [0.6, 0.0, 0.8]), P("^Inferior lobe of left lung$", [0.9, 0.1, 1.0])], count=10, size=0.0022, duration=2), grow(0.8, 0.2, 5)],
 },
 "respiratory/pneumothorax": {
   0: air(),
   1: [flow("air", AIR_RUL + [P("^Superior lobe of right lung$", [0.3, 0.95, 0.5])], count=10, size=0.0025, duration=2.5), pulse(P("^Superior lobe of right lung$", [0.35, 0.95, 0.5]), "air", 0.03, 1.4)],
   2: [grow(0.25, 0.75, 5)],
   3: [pulse(P("^Superior lobe of right lung$", [0.2, 0.6, 0.5]), "air", 0.07, 1.2), grow(0.75, 1.0, 4)],
   5: [flow("air", [P("^Superior lobe of right lung$", [0.15, 0.7, 0.8]), P("^Superior lobe of right lung$", [0.0, 0.75, 1.0])], count=10, size=0.0025, duration=1.6), grow(0.8, 0.1, 5)],
 },
 "respiratory/pulmonary-embolism": {
   0: [flow("deoxygenated", VENOUS_IN + [A("^Inferior lobar artery of right lung$")], count=12, size=0.0026, duration=3)],
   1: [flow("clot", [P("^Popliteal vein \\(left\\)$")] + LEG_VEINS_L[2:] + [A("^Inferior vena cava-th$"), RA, RV] + PULM_ART, count=1, size=0.005, duration=6, loop=False)],
   2: [flow("deoxygenated", [RA, RV] + PULM_ART, count=8, size=0.0024, duration=2.5, loop=False), grow(0.3, 0.6, 4)],
   3: [flow("deoxygenated", [A("^Superior vena cava$"), RA, RV], count=10, size=0.0026, duration=3.5), pulse(RV, "blood", 0.03, 0.7)],
   5: [flow("medicine", [A("^Superior vena cava$"), RA, RV] + PULM_ART, count=10, size=0.002, duration=3), grow(0.6, 0.1, 5)],
 },
 "respiratory/pulmonary-fibrosis": {
   0: air(),
   1: [pulse(P("^Inferior lobe of right lung$", [0.25, 0.2, 0.3]), "immune", 0.035, 1.8), grow(0.05, 0.35, 5)],
   2: [grow(0.35, 0.7, 5)] + air(count=4, duration=3),
   3: [grow(0.7, 1.0, 5), flow("oxygen", [P("^Left superior pulmonary vein$"), P("^Left atrium$")], count=3, size=0.0026, duration=3.5)],
   5: [flow("oxygen", [A("^Trachea$"), A("^Right main bronchus$"), A("^Right inferior lobar bronchus$")], count=10, size=0.0024, duration=2)],
 },
 "respiratory/pulmonary-hypertension": {
   0: [flow("deoxygenated", VENOUS_IN, count=10, size=0.0026, duration=3)],
   1: [grow(0.1, 0.45, 5), flow("deoxygenated", [RV, A("^Pulmonary trunk$"), A("^Right pulmonary artery$")], count=6, size=0.0024, duration=3.5)],
   2: [pulse(P("^Pulmonary trunk$"), "blood", 0.03, 0.8), flow("deoxygenated", [RV, A("^Pulmonary trunk$"), A("^Right pulmonary artery$")], count=4, size=0.0024, duration=4)],
   3: [flow("fluid", [A("^Inferior vena cava-th$"), A("^Inferior vena cava-ab$"), A("^Common iliac vein \\(left\\)$"), A("^External iliac vein \\(left\\)$"), A("^Femoral vein \\(left\\)$")], count=10, size=0.0022, duration=4), grow(0.6, 1.0, 5)],
   5: [flow("medicine", [A("^Superior vena cava$"), RA, RV, A("^Pulmonary trunk$")], count=10, size=0.002, duration=3)],
 },
 "respiratory/sarcoidosis": {
   1: [flow("immune", [A("^Right pulmonary artery$"), {"station": "hilar-right"}], count=10, size=0.002, duration=3), flow("immune", [A("^Pulmonary trunk$"), {"station": "hilar-left"}], count=10, size=0.002, duration=3)],
   2: [grow(0.1, 0.4, 5)],
   3: [grow(0.4, 0.9, 5), pulse(RUL, "immune", 0.05, 1.8)],
   5: [grow(0.6, 0.1, 6)],
 },
 "respiratory/tuberculosis": {
   0: air(),
   1: [flow("bacteria", AIR_RUL, count=12, size=0.0018, duration=2.6)],
   2: [pulse(P("^Superior lobe of right lung$", [0.45, 0.85, 0.35]), "immune", 0.04, 1.6), flow("bacteria", [P("^Superior lobe of right lung$", [0.45, 0.85, 0.35]), {"station": "hilar-right"}, {"station": "paratracheal"}], count=6, size=0.0018, duration=3.5)],
   3: [grow(0.5, 0.85, 5), mucus(P("^Superior lobe of right lung$", [0.45, 0.85, 0.35]))],
   5: [flow("medicine", [A("^Pulmonary trunk$"), A("^Right pulmonary artery$"), RUL], count=10, size=0.002, duration=2.5), grow(0.7, 0.1, 6)],
 },
}

if __name__ == "__main__":
    apply(M)
