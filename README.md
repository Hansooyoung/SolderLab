# SolderLab

<p align="center">
  <img src="assets/branding/solderlab_app_cover.png" alt="SolderLab Cover — Asisten Kendali Mutu Solder Bertenaga Soldy AI" width="760"/>
</p>

**SolderLab** is an offline-first **PCB Solder Quality Control (QC)** application built with Flutter and powered by **Soldy AI** (`Soldy-Net-V7`) — a pure-Dart, on-device inspection engine designed for general THT, SMD, header, IC socket, and custom PCBs.

---

## Core Capabilities

- **On-Device `Soldy-Net-V7` Two-Head Hybrid AI**
  - 80-dimensional domain-invariant geometric, photometric & Fourier symmetry extractor ([soldy_features.py](ai_training/soldy_features.py) synced with [solder_model_engine.dart](lib/services/ai/solder_model_engine.dart)).
  - Two-Head architecture: **Head A Binary Solder Gate** (`80 -> 128 -> 64 -> 2` MLPs + 28 ExtraTrees, gate threshold `0.45`) separating genuine solder joints from copper traces, vias, bare pads, and non-PCB surfaces; and **Head B 6-Class Defect Classifier** (`80 -> 160 -> 80 -> 6` MLPs + 40 ExtraTrees) exported as pure JSON ([soldy_v7_model.json](assets/models/soldy_v7_model.json)) — **zero TFLite native binary friction**.
  - Trained strictly on verified sharp open-source datasets (`PCBSPDefect` Zenodo THT, `zhouyongbing` 1024px PCB, `keremberke`, filtered `ParsaVictor`, purified `AndyLiu`, crisp `furkanulger`, `rltjr_bare_pcb`, and `dtd_negatives`): **97.71% Gate Accuracy** (**97.09% Macro-F1**), **94.76% 6-Class Defect Accuracy** (**87.37% Macro-F1**), and **86.4% Recall / 89.5% Class Match** with **0/300** bare-PCB false positives on unseen held-out full boards.
- **Multi-Scale Live YUV420 Pre-Scan & Uncut Lead Guard**
  - Full-color Android `YUV_420_888` / `BGRA8888` real-time pre-scan with chromatic PCB plausibility guard, 7-channel Multi-Scale Integral Image proposal generator, Neural Gate verification, sensor orientation projection, PCA + 16-ray uncut wire rejection, and 4x4 top-quartile sharpness check ([solder_localizer_service.dart](lib/services/ai/solder_localizer_service.dart), [image_quality_checker.dart](lib/core/utils/image_quality_checker.dart)).
- **Zero-Jank Background Isolate Pipeline**
  - Full 12MP decode, optical quality assessment (blur/exposure/glare), downscaling, CV localization, cropping, and AI classification run inside `Isolate.run(...)` ([ai_inference_service.dart](lib/services/ai/ai_inference_service.dart)).
- **Interactive Soldy Mascot & UX**
  - Animated mascot companion (`SoldyAvatarAnimated`, breathing, natural blinking, reactive `SoldyMood` expressions) and tappable coaching banner (`SoldyCoachBanner`) with reduced-motion and test-safe support.
  - Persistent Bahasa Indonesia (`id` default) and English (`en`) localization, 1-tap manual joint override in inspection detail, SQLite v5 analytics/Pareto charts, `qc_staging` cache cleanup, and PDF/CSV export.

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
