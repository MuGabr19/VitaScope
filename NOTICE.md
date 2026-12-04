# Third-party data and credits

VitaScope's own source code is licensed under the GNU General Public License v3.0 (see `LICENSE`).
The anatomical models in `VitaScope/Resources/Anatomy/` are adapted from the third-party sources below. They stay under those sources' licences, and any redistribution must keep this attribution.

## Z-Anatomy (male model)

- Source: Z-Anatomy, https://github.com/LluisV/Z-Anatomy (also published at https://www.z-anatomy.com)
- Licence: GPL-3.0 in the GitHub repository; CC BY-SA 4.0 on the official Z-Anatomy site
- Based on BodyParts3D, © The Database Center for Life Science (DBCLS), licensed under CC BY-SA
- Changes: converted from FBX to USDZ, merged into 7 layers, cleaned and renamed for structure lookup (`Tools/build_anatomy.py`, `Tools/clean_skin.py`)

## Human Reference Atlas (female model)

- Source: Human Reference Atlas, NIH Common Fund / HuBMAP, https://humanatlas.io
- Licence: CC BY 4.0
- Changes: female skin, pelvis and reproductive organs converted and aligned to the shared body space (`Tools/build_female.py`)

## TotalSegmentator (optional tool, not bundled)

- `Tools/segment_scan.py` calls TotalSegmentator, https://github.com/wasserth/TotalSegmentator, which the user installs separately under its own licence.

## Medical content

The condition files in `VitaScope/Resources/Diseases/` are written for patient education. They are a simplified, approximate visualisation and are not medical advice.
