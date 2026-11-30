# SolderLab

<p align="center">
  <img src="assets/branding/solderlab_app_cover.png" alt="SolderLab — Offline PCB Solder Joint Inspection App" width="760"/>
</p>

**English:** **SolderLab** is an offline Flutter Android app for PCB solder joint inspection using multi-scale localization and pure-Dart machine learning (`Soldy-Net-V7`).

**Bahasa Indonesia:** **SolderLab** adalah aplikasi Android Flutter offline untuk inspeksi sambungan solder PCB menggunakan lokalisasi multi-skala dan machine learning pure-Dart (`Soldy-Net-V7`).

---

## Architecture & Implementation (EN)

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

## Arsitektur & Implementasi (ID)

- **Klasifikator Dua Kepala `Soldy-Net-V7`**
  - Mengekstrak vektor fitur 80-dimensi dari fotometri, gradien lokal, cincin konsentris, harmonik Fourier angular, dan konsistensi solder-mask luar ([soldy_features.py](ai_training/soldy_features.py), [solder_model_engine.dart](lib/services/ai/solder_model_engine.dart)).
  - **Head A (Solder Gate):** 2 MLP (`80 -> 128 -> 64 -> 2`) + 28 ExtraTrees pada ambang terkalibrasi `0.45` untuk memisahkan titik solder asli dari jalur tembaga, via, pad kosong, kaki komponen panjang, dan latar belakang.
  - **Head B (Klasifikator 6 Kelas Cacat):** 2 MLP (`80 -> 160 -> 80 -> 6`) + 40 ExtraTrees dalam format JSON ([soldy_v7_model.json](assets/models/soldy_v7_model.json)) sehingga inferensi berjalan langsung di Dart tanpa runtime biner eksternal.
  - **Data Latih & Hasil Uji Terukur:** Disusun dari dataset PCB/solder sumber terbuka (`PCBSPDefect`, `zhouyongbing`, `keremberke`, `ParsaVictor` tersaring, `AndyLiu` terkurasi, crop `furkanulger`, `rltjr_bare_pcb`, dan negatif keras `dtd_negatives`).
    - Uji patch tersisih: akurasi Head A Gate `97.71%` (`sweep 0.52`, `N = 3,882`); akurasi Head B 6-kelas `94.76%` / Macro-F1 `87.37%` (`N = 2,865`).
    - Uji board penuh tersisih pada ambang `0.45` di 10 board `zhouyongbing`: recall titik `57/66` (`86.4%`), kecocokan kelas `51/57` (`89.5%`), false positive `0/300` pada PCB kosong tanpa solder (`9/454` pada tekstur DTD dalam mode capture).
- **Pre-Scan Kamera Langsung & Pemeriksaan Optik**
  - Memproses frame pratinjau Android `YUV_420_888` / `BGRA8888` memakai filter masker PCB, proposal integral multi-skala 7-kanal, verifikasi gate neural, dan proyeksi orientasi sensor ([solder_localizer_service.dart](lib/services/ai/solder_localizer_service.dart)).
  - Pemotretan memeriksa ketajaman kuartil atas 4x4, batas kecerahan/silau, penolakan kawat panjang via PCA + 16-ray, serta menjalankan inferensi di `Isolate.run(...)` ([image_quality_checker.dart](lib/core/utils/image_quality_checker.dart), [ai_inference_service.dart](lib/services/ai/ai_inference_service.dart)).
- **Alur Aplikasi & Pelaporan Lokal**
  - Lokalisasi UI Bahasa Indonesia (`id`, default) dan Inggris (`en`), koreksi manual per titik solder, riwayat SQLite v5 dengan grafik Pareto cacat, pembersihan berkas sementara, serta ekspor laporan CSV dan PDF.

---

## Visual Preview / Pratinjau Visual

| Splash & Soldy AI | Dashboard Beranda | Setup Meja QC | Kalibrasi Titik | Hasil Soldy AI | Statistik Pareto |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <img src="docs/preview/real_app_screenshots/01_splash_screen.png" width="130"/> | <img src="docs/preview/real_app_screenshots/02_dashboard_home.png" width="130"/> | <img src="docs/preview/real_app_screenshots/03_workstation_setup.png" width="130"/> | <img src="docs/preview/real_app_screenshots/04_joint_review_calibration.png" width="130"/> | <img src="docs/preview/real_app_screenshots/05_inspection_result_reject.png" width="130"/> | <img src="docs/preview/real_app_screenshots/07_statistics_analytics.png" width="130"/> |

---

## Defect Taxonomy / Taksonomi Cacat (7 Classes / 7 Kelas)

| Code | Status | Description (EN) | Deskripsi (ID) |
| :--- | :---: | :--- | :--- |
| `PASS_NORMAL` | `PASS` | Clean concave solder fillet wetting pin & pad (`< 90°`) | Fillet solder cekung bersih membasahi pin & pad (`< 90°`) |
| `D1_BRIDGE` | `FAIL` | Unintended solder bridge shorting adjacent pads or leads | Jembatan solder yang menghubungkan dua pad/pin berdekatan |
| `D2_COLD` | `FAIL` | Dull, disturbed, or grainy cold solder joint | Sambungan solder dingin tampak kusam, kasar, atau retak |
| `D3_INSUFFICIENT` | `FAIL` | Starved solder volume / open barrel / poor pad wetting | Volume timah kurang / rongga terbuka / pembasahan pad buruk |
| `D4_EXCESS` | `FAIL` | Bulbous overfilled solder blob hiding pin contour | Timah berlebih menggembung hingga menutupi kontur pin |
| `D5_PINHOLE` | `FAIL` | Gas pinhole / void / blowhole on solder surface | Lubang gas / rongga kecil pada permukaan solder |
| `NON_SOLDER` | Filtered | Uncut component wire leads, bare traces, component bodies, bench background | Kaki komponen belum dipotong, jalur tembaga, bodi komponen, latar meja |

---

## Repository Structure / Struktur Repositori

```text
├── lib/                    # Flutter app (core, data, services, features, presentation)
├── assets/
│   ├── branding/           # App icons, covers, Soldy SVGs & PNGs
│   └── models/             # Soldy-Net-V7 model weights, metadata, labels.txt
├── test/                   # Unit, widget, screenshot, isolate perf & PCB fixture tests
├── ai_training/            # Python feature extractor, dataset builder & training scripts
├── design/                 # qc_solder_ui.figcraft UI/UX artboard source
└── docs/                   # App screenshot renders
```

---

## Running & Testing / Menjalankan & Pengujian

```bash
# Install dependencies / Pasang dependensi
flutter pub get

# Static analysis / Analisis statis
flutter analyze --no-pub

# Run tests / Jalankan pengujian unit, widget, screenshot & AI lokal
flutter test --no-pub --reporter expanded
```

For retraining `Soldy-Net-V7` or running offline Python validation, see [ai_training/README.md](ai_training/README.md) (untuk melatih ulang model atau validasi Python offline, lihat berkas tersebut).
