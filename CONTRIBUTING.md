# Contributing to VitaScope

Thank you for helping. VitaScope is built for patient education, so accuracy and clear language matter more than anything else.

## Ways to help

1. **Add a condition.** Each condition is one JSON file. You don't need to know Swift.
2. **Review a condition as a clinician.** Check the facts, the severity scale, the story and the Arabic or English wording, and open an issue or a pull request with corrections.
3. **Translate.** Improve the Arabic text, or help add a new language.
4. **Code.** Rendering, DICOM support (compressed transfer syntaxes are on the roadmap), performance and accessibility.

## Adding or editing a condition

1. Read the format in [docs/DISEASE_SCHEMA.md](docs/DISEASE_SCHEMA.md).
2. Create `VitaScope/Resources/Diseases/<system>/<id>.json`. The `id` is kebab-case and matches the file name.
3. Use real structure names from `docs/anatomy_structures.tsv` (or the app's **Explore** tab) in your patterns.
4. Write every patient-facing text in both English (`en`) and Arabic (`ar`). The Arabic should be clear Modern Standard Arabic that a patient understands; put a medical term in brackets once if it helps.
5. Validate the file:

```bash
python3 Tools/validate_diseases.py
```

6. Run the app with `-vsSample <id>` to check how the condition looks, and include a screenshot in your pull request.

## Medical content rules

- Cite a reputable source (a guideline, a textbook, or a source like NICE, WHO or MedlinePlus) in the pull request description for any medical facts you add or change.
- Keep the tone calm and factual. VitaScope explains conditions; it doesn't diagnose or prescribe.
- Always fill in `redFlags` so patients know when to seek urgent care.

## Patient data

**Never commit real patient data.** That includes DICOM files, scans, screenshots of real scans, names, or anything else that could identify a person. Use public, de-identified datasets for testing, and keep your own scans out of the repository.

## Pull requests

- Keep each pull request focused on one change or one condition.
- Make sure the tests and `Tools/validate_diseases.py` pass.
- By contributing, you agree that your contribution is licensed under the GPL-3.0, the same as the rest of the code.
