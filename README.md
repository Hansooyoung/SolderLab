# SolderLab

<p align="center">
  <img src="assets/branding/solderlab_app_cover.png" alt="SolderLab — Offline PCB Solder Joint Inspection App" width="760"/>
</p>

**SolderLab** is an offline Flutter Android app for PCB solder joint inspection using multi-scale localization and pure-Dart machine learning (`Soldy-Net-V7`).

---

## Architecture & Implementation

- **`Soldy-Net-V7` Two-Head Classifier**
  - Extracts an 80-dimensional feature vector covering photometry, local gradients, concentric rings, angular Fourier harmonics, and outer solder-mask consistency ([soldy_features.py](ai_training/soldy_features.py), [solder_model_engine.dart](lib/services/ai/solder_model_engine.dart)).
  - **Head A (Solder Gate):** 2 MLPs (`80 -> 128 -> 64 -> 2`) + 28 ExtraTrees at calibrated threshold `0.45` to separate actual solder joints from copper traces, vias, bare pads, uncut leads, and background textures.
  - **Head B (6-Class Defect Classifier):** 2 MLPs (`80 -> 160 -> 80 -> 6`) + 40 ExtraTrees exported as JSON ([soldy_v7_model.json](assets/models/soldy_v7_model.json)) so inference runs natively in Dart without external runtime binaries.
  - **Training Data & Measured Evaluation:** Curated from public open-source PCB/solder datasets (`PCBSPDefect`, `zhouyongbing`, `keremberke`, filtered `ParsaVictor`, pruned `AndyLiu`, high-res `furkanulger` crops, `rltjr_bare_pcb`, and `dtd_negatives` hard negatives).
    - Held-out patch split: Head A Gate `97.71%` accuracy (`0.52` sweep, `N = 3,882`); Head B 6-class classifier `94.76%` accuracy / `87.37%` Macro-F1 (`N = 2,865`).
    - Held-out full-board test at calibrated threshold `0.45` on unseen `zhouyongbing` boards (`10` boards): `57/66` (`86.4%`) joint recall, `51/57` (`89.5%`) class match, `0/300` false positives on unseen bare un-soldered PCBs (`9/454` on DTD textures in capture mode).
- **Live Camera Pre-Scan & Optical Checks**
  - Processes Android `YUV_420_888` / `BGRA8888` preview frames using PCB mask plausibility filtering, 7-channel multi-scale integral proposals, neural gate verification, and sensor orientation projection ([solder_localizer_service.dart](lib/services/ai/solder_localizer_service.dart)).
  - Photo capture checks 4x4 top-quartile sharpness, brightness/glare bounds, PCA + 16-ray uncut wire rejection, and inference inside `Isolate.run(...)` ([image_quality_checker.dart](lib/core/utils/image_quality_checker.dart), [ai_inference_service.dart](lib/services/ai/ai_inference_service.dart)).
- **App Workflow & Local Reporting**
  - Indonesian (`id`, default) and English (`en`) UI localization, manual per-joint verification and override, SQLite v5 history and Pareto defect chart, temporary staging cleanup, and CSV/PDF report export.

---

## Visual Preview

| Splash & Soldy AI | Dashboard Beranda | Setup Meja QC | Kalibrasi Titik | Hasil Soldy AI | Statistik Pareto |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <img src="docs/preview/real_app_screenshots/01_splash_screen.png" width="130"/> | <img src="docs/preview/real_app_screenshots/02_dashboard_home.png" width="130"/> | <img src="docs/preview/real_app_screenshots/03_workstation_setup.png" width="130"/> | <img src="docs/preview/real_app_screenshots/04_joint_review_calibration.png" width="130"/> | <img src="docs/preview/real_app_screenshots/05_inspection_result_reject.png" width="130"/> | <img src="docs/preview/real_app_screenshots/07_statistics_analytics.png" width="130"/> |

---

## Defect Taxonomy (7 Classes)

| Code | Status | Description |
| :--- | :---: | :--- |
| `PASS_NORMAL` | `PASS` | Clean concave solder fillet wetting pin & pad (`< 90°`) |
| `D1_BRIDGE` | `FAIL` | Unintended solder bridge shorting adjacent pads or leads |
| `D2_COLD` | `FAIL` | Dull, disturbed, or grainy cold solder joint |
| `D3_INSUFFICIENT` | `FAIL` | Starved solder volume / open barrel / poor pad wetting |
| `D4_EXCESS` | `FAIL` | Bulbous overfilled solder blob hiding pin contour |
| `D5_PINHOLE` | `FAIL` | Gas pinhole / void / blowhole on solder surface |
| `NON_SOLDER` | Filtered | Uncut component wire leads, bare traces, component bodies, bench background |

---

## Repository Structure

```text
├── lib/                    # Clean-architecture Flutter app (core, data, services, features, presentation)
├── assets/
│   ├── branding/           # App icons, hero covers, Soldy SVGs & raster PNGs
│   └── models/             # Soldy-Net-V7 Two-Head model weights, metadata, labels.txt
├── test/                   # Unit, widget, screenshot, isolate perf & open-source PCB fixture suites
├── ai_training/            # Python feature extractor, dataset builder & Soldy-Net-V7 training scripts
├── design/                 # qc_solder_ui.figcraft UI/UX artboard source
└── docs/                   # Real engine screenshot renders
```

---

## Running & Testing

```bash
# Install Dart/Flutter dependencies
flutter pub get

# Static analysis
flutter analyze --no-pub

# Run complete unit, widget, screenshot & on-device AI verification suite
flutter test --no-pub --reporter expanded
```

To retrain `Soldy-Net-V7` from clean open-source datasets or re-run offline Python validation, see [ai_training/README.md](ai_training/README.md).
