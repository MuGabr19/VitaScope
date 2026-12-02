# VitaScope disease file format (v2)

Each condition is one JSON file in `VitaScope/Resources/Diseases/<system>/<id>.json`.
The app loads every file at start-up; `python3 Tools/validate_diseases.py` must pass with no errors.

The app is for **patient education** first (a doctor shows it to a patient, or a patient explores
alone) and for clinicians second. Every patient-facing text exists in **English (`en`) and Arabic (`ar`)**.
Arabic is clear Modern Standard Arabic a patient in Egypt understands (no heavy jargon; put the medical
term in brackets once if useful, e.g. "تصلب الشرايين (Atherosclerosis)").

## Coordinate conventions

The body is one shared space: metres, Y up, the patient faces +Z, **+X is the patient's LEFT**, feet at y = 0,
height ≈ 1.74 m. `rel` points are `[x, y, z]` fractions (0…1) of a structure's bounding box:
x = patient right → left, y = feet → head, z = back → front. `[0.5, 0.5, 0.5]` is the centre.

Structure names come from `docs/anatomy_structures.tsv` (columns: id, name, layer, tissue, sex, min, max).
Every place that takes a **pattern** takes a case-insensitive regular expression matched against those
names, e.g. `"^Superior lobe of right lung$"`, `"^Kidney \\(left\\)$"` (escape brackets in JSON as `\\(`).
Anchor with `^…$` whenever you mean one structure. Notes:
- The whole `Liver` mesh is hidden; use the Couinaud segments (`"segment of liver"`).
- The brain lives in the `nerves` layer (lobes: `^Frontal lobe$`, `^Parietal lobe$`, `^Temporal lobe$`,
  `^Occipital lobe$`, `^Insula$`, `^Cerebellum \\(left\\)$`, `White matter of telencephalon \\(left\\)` …).
- Female-only structures (uterus, ovaries …) have sex `female`; set `"sex": "female"` on such conditions.

## Top level

```jsonc
{
  "id": "lung-cancer",                     // kebab-case, unique, equals the file name
  "system": "respiratory",                 // cardiovascular | respiratory | nervous | digestive | hepatobiliary |
                                           // urinary | reproductive | endocrine | musculoskeletal | blood | eye-ent | skin
  "name": { "en": "Lung Cancer", "ar": "سرطان الرئة" },
  "synonyms": ["lung cancer", "nsclc", "سرطان الرئة", "ورم بالرئة"],   // diagnosis text matching (en + ar, lower case)
  "complaints": ["haemoptysis", "weight loss", "كحة بدم"],              // complaint keywords → suggestions
  "focus": "lungs",                        // body | head | chest | heart | lungs | upperAbdomen | abdomen | pelvis | legs
  "sex": null,                             // or "female" / "male"
  "involves": "lobe of right lung$|bronch",// optional extra structures kept solid in focus mode
  "reveal": ["organs"],                    // layers switched on: skin muscles skeleton organs arteries veins nerves
  "scale": {                               // what the severity slider means
    "kind": "stage",                       // severity | stage | grade
    "levels": [                            // labels shown along the slider (2–5, ascending "at")
      { "at": 0.0,  "en": "Stage I",  "ar": "المرحلة الأولى" },
      { "at": 0.35, "en": "Stage II", "ar": "المرحلة الثانية" },
      { "at": 0.6,  "en": "Stage III","ar": "المرحلة الثالثة" },
      { "at": 0.85, "en": "Stage IV", "ar": "المرحلة الرابعة" }
    ]
  },
  "default": 0.5,                          // severity shown first (0…1)
  "effects": [ … ],                        // what the 3D body shows, see below
  "story": [ … ],                          // the guided patient explanation, see below
  "facts": {                               // short bullet lists, en + ar, 2–6 items each
    "symptoms":   { "en": [ … ], "ar": [ … ] },
    "causes":     { "en": [ … ], "ar": [ … ] },   // causes & risk factors
    "tests":      { "en": [ … ], "ar": [ … ] },
    "treatment":  { "en": [ … ], "ar": [ … ] },
    "prevention": { "en": [ … ], "ar": [ … ] },   // may be empty lists
    "redFlags":   { "en": [ … ], "ar": [ … ] }    // when to seek urgent care
  },
  "clinical": {                            // clinician view, English only
    "summary": "…",                        // 2–4 sentences, precise
    "mechanism": ["…", "…"]                // 3–6 pathophysiology steps
  }
}
```

## Effects

Every effect may carry `"from": 0.0…1.0` — it only appears once the severity reaches that value and
grows from there (use it for staging: nodes from stage III, metastases at stage IV, varices late …).
Magnitudes below are the value at full severity; lower severity interpolates from normal.

### Lesions drawn on/in tissue
| type | fields | use |
|---|---|---|
| `lesion` | `targets` (pattern), `at` {`structure`, `rel`} **or** `territory` {`vessel`, `fraction`}, `kind`, `radius` (m) | a region of the organ surface/volume that changed. `kind`: `infarct` (pale necrosis with red rim), `infection` (consolidation/pus), `fluid` (oedema/congestion), `emphysema` (destroyed air spaces), `fibrosis` (nodular scarring, cirrhosis), `ischemia` (core + penumbra), `hemorrhage`, `inflammation` (hot, swollen), `effusion` (fluid layering at the lowest point). **Never use `lesion` for a tumour** – use `tumor`. `territory` centres the lesion on the distal part of a vessel (its supply territory). |
| `tumor` | `in` (pattern), `rel`, `radius` (m, at full severity), `style`: `spiculated` (carcinoma), `lobulated`, `smooth` (benign/encapsulated), `infiltrative` | a real 3D mass inside the organ. The host organ turns glass-like so the mass is seen in place. Radius ≈ real size (a 3 cm tumour = 0.015). |
| `mass` | `in`, `rel`, `radius`, `kind`, `count` (default 1), `onSurface` (default false), `spread` (default 0.35) | small discrete objects: `stone`, `cyst`, `hematoma`, `fibroid`, `varix`, `clot`, `plaque`, `abscess`, `polyp`, `nodule`. `onSurface` snaps to the surface; `spread` scatters several around `rel` (fraction of the structure size). |
| `lymphNodes` | `stations` (list), `size` (m, default 0.008) | enlarged malignant/reactive lymph nodes. Stations: `neck-right`, `neck-left`, `supraclavicular-right`, `supraclavicular-left`, `axillary-right`, `axillary-left`, `paratracheal`, `subcarinal`, `hilar-right`, `hilar-left`, `para-aortic`, `mesenteric`, `porta-hepatis`, `iliac-right`, `iliac-left`, `inguinal-right`, `inguinal-left`. |
| `metastases` | `to` (list), `count` (default 3), `size` (default 0.008) | secondary deposits: `liver`, `lung`, `bone`, `brain`, `adrenal`, `peritoneum`. |

### Vessels and organs
| type | fields | use |
|---|---|---|
| `occlusion` | `vessels` (pattern: all with no flow), `clotIn` (pattern), `at` (rel inside clotIn) | thrombus/embolus blocking flow |
| `stenosis` | `vessels`, `plaques` (count at full severity) | atherosclerotic narrowing, slower flow |
| `aneurysm` | `vessel`, `factor` (diameter ×) | dilated, pulsing vessel |
| `enlarge` | `structures`, `factor` | organomegaly / hypertrophy / swelling |
| `shrink` | `structures`, `factor`, `toward` (rel point of their combined box) | atrophy, collapse (pneumothorax) |
| `highlight` | `structures` | throbbing glow (inflamed duct, spasm, calcified valve) |
| `bullae` | `count` | emphysematous bullae in the upper lobes |

### Whole-body physiology and signs
`heartRate`, `respRate`, `breathingDepth`, `contractility`, `cardiomegaly`, `circulation`, `hyperinflation`
take `"value"` (a factor, 1 = normal). `irregularRhythm` takes nothing.
Signs on the skin take `"value"` 0…1: `jaundice`, `cyanosis`, `pallor`, `ascites`;
`legEdema` takes `"left"` and `"right"`.

## Story (patient education)

4–7 chapters that walk a patient through the condition. Each chapter drives the 3D scene:

```jsonc
{
  "title": { "en": "Your lungs", "ar": "الرئتان" },
  "text":  { "en": "…", "ar": "…" },      // 1–3 short sentences, plain language, ≤ 260 characters
  "stage": 0.0,                             // disease progression shown (0 = healthy body, 1 = full severity)
  "camera": { "focus": "lungs" },           // or { "structure": "^Superior lobe of right lung$", "angle": "front" }
                                            // angle: front | left | right | back | top; optional "zoom" (0.5–2, default 1)
  "highlight": "lobe of (right|left) lung$",// optional: structures to emphasise in this chapter
  "labels": [                               // optional, ≤ 3: callouts pinned to structures
    { "structure": "^Trachea$", "text": { "en": "Windpipe", "ar": "القصبة الهوائية" } }
  ]
}
```

Recommended arc: **normal anatomy and function (stage 0)** → **what goes wrong / cause** → **the disease
at its typical stage** → **how it progresses or complicates (stage 1)** → **what you feel** →
**how it is treated / what you can do**. Be accurate, calm and non-alarming; never promise outcomes.

A chapter at `stage: 0` (without a `grow` motion) shows the healthy body, whatever the effects say.

### Motions (mechanism animations)

Each chapter may carry `"motions": [ … ]`, played while the chapter is on screen. Every chapter that
explains *how* something happens should animate it.

| type | fields | shows |
|---|---|---|
| `flow` | `path` (steps), `kind`, `count` (default 6), `size` (m, default 0.004), `duration` (s per pass, default 3), `loop` (default true) | objects travelling along a path: blood, a clot, cancer cells, a stone, nerve signals, acid, bacteria … `loop: false` = each object travels once, stays at the end (a clot that lodges), then the pass repeats |
| `grow` | `from`, `to` (stage 0…1), `duration` | the disease progressing in front of the patient: the stage animates from → to, holds, repeats (a tumour growing, a cyst swelling, healing when `to` < `from`) |
| `wave` | `sequence` (patterns, ≥ 2), `period` (s per step), `cumulative` | a signal sweeping over structures in turn (seizure spread, conduction, ascending paralysis, disease spreading) |
| `pulse` | `at` (step), `kind`, `radius` (m), `period` | rings spreading from a point (a bleed, pain, swelling, an immune reaction) |

**Path steps** (a `flow` path is a list, joined and smoothed):
- `{ "structure": "^Left atrium$", "rel": [x, y, z] }`: a point (centre when `rel` is left out);
- `{ "station": "hilar-right" }`: a lymph-node station (same names as `lymphNodes`);
- `{ "along": "^Ureter \\(left\\)$", "start": 0, "end": 0.3 }`: follow the centre line of a vessel, nerve,
  duct or tube. It continues from the previous step's end, or heads toward the next step; a run on its
  own goes head-to-feet (`"reverse": true` for feet-to-head). `start`/`end` cut a part of it.

**Kinds**: `blood`, `oxygen` (red), `deoxygenated` (blue), `clot`, `plaque`, `cells` (cancer), `immune`,
`bacteria`, `virus`, `impulse` (nerve/electrical signal), `stone`, `urine`, `bile`, `acid`, `food`, `fluid`,
`pus`, `protein`, `dopamine`, `hormone`, `medicine`, `air`, `smoke`, `sperm`.

Recipes: blood-borne spread = tumour → draining vein → heart → artery → target organ; lymphatic spread =
tumour → stations in order; treatment = `medicine` flowing to the target, often with `grow` from high to low.
