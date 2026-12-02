# SolderLab

<p align="center">
  <img src="assets/branding/solderlab_app_cover.png" alt="SolderLab — Offline PCB Solder Joint Inspection Prototype" width="760"/>
</p>

**SolderLab** is an offline Flutter Android prototype for inspecting PCB solder joints with a phone camera. It helps distinguish normal solder fillets from five common defects and generates local inspection reports without an internet connection.

> **Current Status & Limitations:**
> Built as an **educational and experimental prototype**, not a replacement for industrial Automated Optical Inspection (AOI) systems. Its lightweight classifier was trained on curated open-source PCB datasets; real-world mobile capture accuracy remains sensitive to lighting, focus, camera angle, and framing distance. Users can manually inspect and override every detected joint.

---

## Key Features

- **Offline Joint Classification:** Flags normal joints (`PASS_NORMAL`) and five defect categories (`bridge`, `cold`, `insufficient`, `excess`, `pinhole`) directly on-device.
- **Capture Quality Screening:** Filters out blurry or overexposed shots and rejects non-solder elements such as bare traces, component bodies, and uncut leads.
- **Manual Per-Joint Review:** Lets users verify or override each classified joint before saving a report.
- **Local History & Reporting:** Stores inspection history in local SQLite, summarizes defect frequency with a Pareto chart, and exports CSV/PDF reports.
- **Bilingual UI:** Supports English (default) and Indonesian.

---

## Recognized Joint Classes

| Code | Status | Description |
| :--- | :---: | :--- |
| `PASS_NORMAL` | `PASS` | Clean concave solder fillet wetting both pin and pad (`< 90°`) |
| `D1_BRIDGE` | `FAIL` | Unintended solder bridge shorting adjacent pads or leads |
| `D2_COLD` | `FAIL` | Dull, disturbed, grainy, or cracked cold solder joint |
| `D3_INSUFFICIENT` | `FAIL` | Starved solder volume with incomplete pin/pad wetting |
| `D4_EXCESS` | `FAIL` | Overfilled solder blob obscuring the pin contour |
| `D5_PINHOLE` | `FAIL` | Surface pinhole, blowhole, or gas void |
| `NON_SOLDER` | Filtered | Uncut leads, bare copper traces, component bodies, bench background |

---

## Quick Start

```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis
flutter analyze --no-pub

# 3. Run unit, widget, screenshot, and fixture tests
flutter test --no-pub --reporter expanded
```

---

<details>
<summary><strong>Technical Architecture, Evaluation & Project Structure</strong></summary>

### Lightweight Two-Head Classifier (`Soldy-Net-V7`)
- Extracts an 80-dimensional image feature vector (photometry, local gradients, concentric rings, angular Fourier harmonics, and outer solder-mask consistency) implemented in [`ai_training/soldy_features.py`](ai_training/soldy_features.py) and [`lib/services/ai/solder_model_engine.dart`](lib/services/ai/solder_model_engine.dart).
- **Head A (Solder Gate):** 2 MLPs (`80 -> 128 -> 64 -> 2`) + 28 ExtraTrees at calibrated threshold `0.45` to separate actual solder joints from non-solder structures.
- **Head B (6-Class Defect Classifier):** 2 MLPs (`80 -> 160 -> 80 -> 6`) + 40 ExtraTrees exported as JSON ([`assets/models/soldy_v7_model.json`](assets/models/soldy_v7_model.json)) so inference runs in pure Dart without external native ML binaries.

### Measured Evaluation on Public Datasets
Curated from open-source PCB datasets (`PCBSPDefect`, `zhouyongbing`, `keremberke`, filtered `ParsaVictor`, pruned `AndyLiu`, `furkanulger` crops, `rltjr_bare_pcb`, and `dtd_negatives` hard negatives):
- **Held-out patch split:** Head A Gate `97.71%` accuracy (`0.52` sweep, `N = 3,882`); Head B 6-class classifier `94.76%` accuracy / `87.37%` Macro-F1 (`N = 2,865`).
- **Held-out full-board test (`10` unseen `zhouyongbing` boards, threshold `0.45`):** `57/66` (`86.4%`) joint recall, `51/57` (`89.5%`) class match, `0/300` false positives on unseen bare PCBs (`9/454` on DTD textures in capture mode).

### Repository Structure
```text
├── lib/           # Flutter app (camera pre-scan, quality checks, inference engine, SQLite, UI)
├── assets/
│   ├── branding/  # App icons, cover art, and graphic assets
│   └── models/    # Soldy-Net-V7 JSON weights, metadata, and labels.txt
├── test/          # Unit, widget, screenshot, isolate performance, and PCB fixture tests
├── ai_training/   # Python feature extraction, dataset builder, and retraining scripts
└── design/        # UI artboard source files
```

For model retraining or offline Python evaluation, see [`ai_training/README.md`](ai_training/README.md).

</details>

<details>
<summary><strong>Ringkasan Bahasa Indonesia</strong></summary>

**SolderLab** adalah prototipe aplikasi Android offline (Flutter) untuk membantu memeriksa sambungan solder PCB lewat kamera ponsel—membedakan solder normal dari 5 jenis cacat umum (*bridge, cold, insufficient, excess, pinhole*), mendukung koreksi manual per titik, menyimpan riwayat SQLite, dan mengekspor laporan CSV/PDF. Model dilatih dari dataset PCB sumber terbuka dan bukan pengganti alat inspeksi industri (AOI); hasil pemotretan nyata tetap bergantung pada pencahayaan dan fokus kamera.

</details>
