# VitaScope

**See the disease, not just the diagnosis.**

VitaScope is a free, open-source iPhone and iPad app. You enter a patient's age and diagnosis (in English or Arabic), and it shows a **living, layered 3D model of the human body** with the condition drawn on the affected organ. The model has more than 1,000 real anatomical structures. The heart beats, the lungs breathe, and a blood pulse travels through the arteries and veins. A narrated, step-by-step story then explains the disease to the patient.

Everything runs **on the device**. There is no server and no account, and no patient data ever leaves the phone.

> ⚠️ **Educational visualisation only.** VitaScope is approximate and is **not** a diagnostic or medical device. Don't use it to make clinical decisions.

| | | | |
|---|---|---|---|
| ![Full body](docs/preview_body.png) | ![Beating heart](docs/preview_heart.png) | ![Female model](docs/female_body.png) | ![Scan reconstruction](docs/patient_scan.png) |

## Why VitaScope

Doctors explain diagnoses every day to patients who can't picture what is happening inside their own bodies. Students learn anatomy from static atlases. Most 3D anatomy tools are closed, paid, English-only, and not tied to any specific patient.

VitaScope is built to close that gap:

- **Patient education first.** A doctor can show the patient their own condition at the bedside, or the patient can explore it alone.
- **Bilingual, English and Arabic.** Every patient-facing text is in both languages, including diagnosis matching for colloquial Arabic.
- **Private by design.** Rendering, DICOM reading and 3D reconstruction all happen on the device.
- **Open data, open tools.** It is built on Z-Anatomy / BodyParts3D and the NIH Human Reference Atlas, and the conversion and segmentation pipelines are included so others can reuse them.

## Features

### Anatomy
- 7 layers you can toggle, each with an opacity control: skin, muscles, skeleton, organs, arteries, veins, and nervous system and brain.
- Tap any structure to see its name and tissue type. **Focus** flies the camera to it, and **Hide** removes it so you can see what's behind.
- **Explore** lets you search all 1,000+ structures by name (aorta, femur, vagus…).
- Female patients get a female model (body shape, pelvis and reproductive organs from the Human Reference Atlas), and male-specific structures are hidden automatically.

### Living physiology
- A heartbeat with real chambers: the atria contract before the ventricles, and the coronary vessels move with the heart.
- Breathing that moves the 5 lung lobes, the bronchial tree, the ribs, the diaphragm and the chest wall.
- A **blood pulse (Metal shader)**: waves leave the heart through the arteries with every beat and return through the veins, at a speed tied to the heart rate.

### Conditions
- **104 conditions across 10 body systems**: cardiovascular, respiratory, nervous, digestive, hepatobiliary, urinary, reproductive, endocrine, musculoskeletal and blood.
- Pathology is drawn as gross pathology on the real structures (infarcts, clots, tumours, stones, effusions), not as glowing blobs.
- A severity, stage or grade slider controls how the disease looks. Labs and vitals (troponin, BNP, WBC, CRP, SpO₂, blood pressure) set the severity, and Child-Pugh, MELD and CRB-65 are built in.
- **Cutaway focus mode** removes anything unrelated between the camera and the affected organs, like a dissection.

### Narrated patient story
- A ▶️ button reads the condition aloud step by step, with the free, offline iOS voice.
- The 3D model **builds the disease up with each chapter**: a healthy body first, then the lesion grows.
- Each condition also has symptoms, causes, tests, treatment, prevention and red flags, in English and Arabic.

### Patient imaging (DICOM)
- Import a CT or MRI DICOM folder from the Files app, choose the series, and view it in three planes with window presets (soft tissue, lung, bone, brain, liver).
- Build the patient's own 3D anatomy on the device: body surface, bones and lungs from CT (thresholds + Surface Nets).
- **AI organ segmentation**: `Tools/segment_scan.py` runs [TotalSegmentator](https://github.com/wasserth/TotalSegmentator) on a Mac and produces a `.usdz` with more than 100 of the patient's organs and their volumes. Import it into the app, and it aligns automatically with the anatomical model.
- Real cross-sections in three planes, plus an MRI-style false-colour mode.

## Getting started

Requirements: a Mac with **Xcode 16+**, [Homebrew](https://brew.sh), and an iPhone or iPad on **iOS 18+**.

```bash
brew install xcodegen
```

```bash
git clone https://github.com/MuGabr19/VitaScope.git
```

```bash
cd VitaScope && xcodegen generate && open VitaScope.xcodeproj
```

In Xcode, open **Signing & Capabilities**, choose your own Apple ID under **Team**, and change the Bundle Identifier to something unique. Connect your device and press ▶️ Run.

> Run it on a real device. The Simulator has no real GPU, so the first use of each shader can take 10–30 seconds there. On an iPhone it takes well under a second and is cached.

### Tests

```bash
xcodebuild test -project VitaScope.xcodeproj -scheme VitaScope -destination 'platform=iOS Simulator,name=iPhone 16'
```

The tests cover diagnosis matching (English and Arabic), the condition library, Child-Pugh / MELD / CRB-65, label layout, geometry helpers and the lighting environment.

```bash
python3 Tools/validate_diseases.py
```

This checks every condition file against the schema and the real structure names.

Developer launch arguments (`-vsPerf`, `-vsSample <id>`, `-vsFocus <region>`, `-vsChapter <n>`, `-vsLang ar|en`, `-vsTab none`) are listed in `VitaScope/App/LaunchOptions.swift`.

## Project structure

```
VitaScope/
  App/          Entry point, theme, launch options, localisation (Arabic / English)
  Models/       Patient, condition library and loader, clinical scores, narrator
  Scene/        3D body, physiology, materials, Metal shaders, camera, cutaway
  DICOM/        DICOM reader, volume, on-device 3D reconstruction (Surface Nets)
  Views/        Screens and controls
  Resources/
    Anatomy/    USDZ + compiled .reality models (male + female) and manifest.json
    Diseases/   One JSON file per condition, grouped by body system
Tools/          Model conversion, scan segmentation, condition tooling and validation
docs/           Condition file format, structure index, preview images
```

## Contributing

The most valuable contributions are **new conditions** and **review of existing ones by clinicians**. Each condition is a single JSON file, so you don't need to know Swift to add one. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [condition file format](docs/DISEASE_SCHEMA.md).

## Roadmap

1. Read compressed DICOM (JPEG / JPEG 2000) directly in the app.
2. Optional language-model help for understanding free-text diagnoses.
3. More conditions: fractures, eye and ENT, skin, and pregnancy.
4. More languages for the patient story.

## License and credits

- The VitaScope source code is licensed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).
- The anatomical models are derived from third-party open data under their own licences (Z-Anatomy / BodyParts3D, and the NIH Human Reference Atlas). See [NOTICE.md](NOTICE.md) for the full credits and terms.
