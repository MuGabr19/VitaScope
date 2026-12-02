# VitaScope

An iPhone/iPad app that turns patient data (age plus diagnosis at minimum) into a **real, living, layered 3D anatomical model**. More than 1,000 named anatomical structures. The heart beats with its real chambers, the five lung lobes breathe, and a blood pulse travels through the real arteries and veins. The patient's condition is drawn directly onto the affected organ, with an explanation alongside.

> Educational visualisation only. It is approximate and is not a diagnostic tool.

| | | | |
|---|---|---|---|
| ![body](docs/preview_body.png) | ![heart](docs/preview_heart.png) | ![female](docs/female_body.png) | ![scan](docs/patient_scan.png) |

## Tech stack (all free)
- **Swift + SwiftUI**: the interface
- **RealityKit + Metal shaders**: 3D rendering, blood-flow animation, lesions and cross-sections
- **Real anatomical models** derived from Z-Anatomy / BodyParts3D: 1,011 structures and about 1.2 million triangles, converted to USDZ (20MB)
- Everything runs **on the device**. No server, and no patient data leaves the phone.

## Running it on a Mac

1. Install **Xcode 16** or later (free from the App Store) and **Homebrew** if you don't have them.
2. Install XcodeGen:

```bash
brew install xcodegen
```

3. Inside the project folder:

```bash
xcodegen generate
```

```bash
open VitaScope.xcodeproj
```

4. In Xcode: **Signing & Capabilities** → pick your Apple ID under Team and change the Bundle Identifier to something unique.
5. Connect your iPhone (iOS 18 or later) and press ▶️ Run.

> Run it on a real iPhone, not the Simulator: the Metal shaders and performance are best on the device.

## Features

**Anatomy**
- 7 layers you can toggle on/off with opacity control: skin, muscles (196), skeleton (110), organs (84), arteries (249), veins (151), nervous system and brain (219)
- **Tap** any structure to get its name and tissue type → **Focus** flies the camera to it, **Hide** removes it so you can see what's behind
- **Explore**: search all 1,000+ structures by name (aorta, femur, vagus...)
- Female patients: male-specific organs are hidden automatically

**Realistic rendering**
- Studio image-based lighting (generated on the device) gives wet organs real reflections
- Procedural surface detail per tissue: liver lobules, muscle fibres, lung lobules with carbon specks, epicardial fat on the heart, bone pores, serosal vessels on the bowel, plus light scattering under the surface
- **Cutaway focus mode**: anatomy stays solid and anything unrelated between the camera and the affected organs is removed (like a dissection), instead of stacked see-through layers
- Pathology looks like gross pathology (no glowing blobs): tumours with haemorrhage and necrosis, clots with fibrin bands, gritty plaques and stones

**Living physiology**
- Heartbeat with the real ventricles, atria that contract before the ventricles, and coronary arteries and cardiac veins that move with the heart
- Breathing: the 5 lung lobes, the bronchial tree, the ribs and sternum, the diaphragm, and the chest-wall skin
- **Blood pulse (Metal shader)**: waves leave the heart through the arteries with every beat and return through the veins, at a speed tied to the heart rate

**Imaging**
- **Real cross-sections** in three planes (axial, coronal, sagittal) with a slider that moves through the body
- **MRI-style mode** with false colours (fluid bright, air dark)

**Female model**
- For a female patient: female skin (body shape and breasts), female pelvis, uterus, cervix, ovaries, fallopian tubes, vagina, ligaments and uterine vessels, from the **Human Reference Atlas (NIH/HuBMAP, CC BY 4.0)**
- The male skin, pelvis and genitalia are hidden automatically

**Narrated explanation**
- A ▶️ button reads the disease aloud step by step (iOS voice, free and offline)
- The 3D model **builds the disease up with each step**: healthy body in the introduction, then the lesion grows step by step, and the current step is highlighted on screen

**Patient imaging (DICOM)**
- Import a DICOM folder (CT/MRI) from the Files app → choose the series → **slice viewer** in 3 planes with window presets (soft tissue, lung, bone, brain, liver)
- **Build the patient's own 3D anatomy on the device**: body surface, bones and lungs from the CT (thresholds + Surface Nets), or a manual threshold for MRI
- **Real organs with AI**: run `Tools/segment_scan.py` (TotalSegmentator, free) on a Mac → it produces a `.usdz` file containing more than 100 of the patient's own organs plus their volumes in mL → import it into the app
- The patient's scan is **aligned automatically** with the anatomical model (using the lungs/liver/kidneys), with a manual height correction
- Everything runs on the device; nothing is uploaded

**Diseases (24)**, all tied to the real anatomy:

| Cardiovascular | Respiratory | Nervous | Digestive / urinary | Reproductive (female) |
|---|---|---|---|---|
| Heart attack (LAD) | Pneumonia | Ischaemic stroke (MCA) | Liver cirrhosis | Uterine fibroids |
| Coronary artery disease | Pulmonary embolism | Brain haemorrhage | Gallstones + cholecystitis | Ovarian cyst |
| Heart failure | COPD | | Appendicitis | |
| Atrial fibrillation | Lung cancer | | Acute pancreatitis | |
| Hypertension | Pneumothorax | | Kidney stone + hydronephrosis | |
| Aortic stenosis | Pleural effusion | | | |
| Abdominal aortic aneurysm | Asthma | | | |
| DVT | | | | |

Plus a healthy baseline. Labs (troponin, BNP, WBC, CRP, SpO₂, BP) set the severity, and vitals you enter take priority over the template's estimates.

## Tests
```bash
xcodebuild test -project VitaScope.xcodeproj -scheme VitaScope -destination 'platform=iOS Simulator,name=iPhone 16'
```
Covers diagnosis matching (English and Arabic), the condition library, Child-Pugh / MELD / CRB-65, label layout, geometry helpers and the lighting environment.

Developer launch arguments (`-vsPerf`, `-vsSample <id>`, `-vsFocus <region>`, `-vsChapter <n>`, `-vsLang ar|en`, `-vsTab none`) are listed in `App/LaunchOptions.swift`. With `-vsPerf`, load phases and frame times go to `Documents/perf.log`.

> The Simulator has no real GPU: the first time each shader is used it can take 10–30 s before the body appears. On an iPhone this takes well under a second and is cached.

## Project structure
```
VitaScope/
  App/                 App entry point, theme, localisation (Arabic / English)
  Models/              Patient, disease library, layers
  Scene/
    BodyScene.swift          Builds the body, physiology, diseases, cutaway
    AnatomyStore.swift       Parses the anatomy once per launch; viewers get clones
    StudioEnvironment.swift  Image-based lighting
    AnatomyShaders.metal     Blood flow, lesions, cross-section
    Materials.swift          Tissue materials + MRI mode
    AnatomyManifest.swift    Structure index
  DICOM/               DICOM reader, volume, 3D reconstruction (Surface Nets)
  Resources/Anatomy/   USDZ files (male + female) + manifest.json
  Views/               Screens and controls (including importing and viewing scans)
Tools/
  build_anatomy.py     Converts Z-Anatomy FBX → USDZ
  build_female.py      Adds the female model from the Human Reference Atlas
  segment_scan.py      Segments the patient's scan with TotalSegmentator → USDZ
  render_preview.py    Preview images
```

### Adding a new disease
In `Models/DiseaseLibrary.swift`, add a `DiseaseTemplate` and build it from ready-made effects that use the real structure names:
- `.lesion(targets:anchor:kind:radius:)`: a lesion on a specific organ (infarct, infection, fluid, emphysema, fibrosis, ischaemia)
- `.occlusion(vessels:clotIn:clotAt:)`: a clot plus a vessel with no flow
- `.stenosis`, `.enlarge`, `.aneurysm`, `.bullae`, plus heart rate, breathing and contractility

Structure names are in `Resources/Anatomy/manifest.json`, or you can find them through the app's Explore tab.

### Rebuilding the models
```bash
uv venv -p 3.11 .venv && uv pip install -p .venv/bin/python bpy usd-core numpy
```
```bash
.venv/bin/python -c "import sys; sys.argv=['b','--src','<FBX folder>','--out','VitaScope/Resources/Anatomy']; exec(open('Tools/build_anatomy.py').read())"
```

### Compiling the anatomy for fast loading
After rebuilding any `.usdz` layer, compile them into RealityKit's runtime format (the app loads these in about
1 s on an iPhone 14; the raw USD took up to 35 s when iOS had to re-process it):
```bash
Tools/compile_reality.sh
```

### Segmenting a patient's scan on a Mac
```bash
pip install TotalSegmentator scikit-image usd-core
```
```bash
python Tools/segment_scan.py <DICOM folder or scan.nii.gz> patient.usdz --fast
```
Remove `--fast` for higher accuracy (slower), add `--mr` for MRI, and use `--device mps` on Apple silicon Macs. Then send `patient.usdz` to the iPhone (AirDrop or Files) and import it from the form.

## ⚠️ Model license (read before publishing)
- The models were taken from the [Z-Anatomy](https://github.com/LluisV/Z-Anatomy) GitHub repository, which is licensed under **GPL-3.0**. That's fine for development and personal use.
- The female model is from the Human Reference Atlas under **CC BY 4.0**: commercial use is allowed with attribution (already on the app's credits screen).
- **Before publishing on the App Store**: the same models are published on the official Z-Anatomy site under **CC BY-SA 4.0** (based on BodyParts3D). Use that version, which permits commercial use with attribution, and keep the credits screen in the app. The adapted models themselves must stay under the same licence (share-alike); your app code is not affected.

## Next steps
1. Reading compressed DICOM (JPEG / JPEG 2000) directly in the app
2. Understanding the diagnosis with an optional language model
3. More diseases (fractures, tumours in other organs, pregnancy)
