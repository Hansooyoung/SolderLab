# SolderLab

<p align="center">
  <img src="assets/branding/solderlab_app_cover.png" alt="SolderLab — Prototipe Aplikasi Pemeriksaan Sambungan Solder PCB" width="760"/>
</p>

**SolderLab** adalah prototipe aplikasi Android offline (Flutter) untuk membantu memeriksa kualitas sambungan solder pada papan sirkuit (PCB) menggunakan kamera ponsel.

> **Status & Keterbatasan Saat Ini:**
> Aplikasi ini dibuat sebagai **prototipe pembelajaran dan eksperimen**, bukan pengganti alat inspeksi PCB industri (AOI). Model klasifikasi ringan yang digunakan dilatih dari kumpulan gambar PCB sumber terbuka; pada penggunaan nyata dengan kamera ponsel, hasilnya tetap sangat dipengaruhi pencahayaan, fokus kamera, dan jarak pengambilan gambar. Pengguna tetap dapat meninjau dan mengoreksi hasil per titik solder secara manual.

---

## Fitur Utama

- **Deteksi & Klasifikasi Offline:** Mengenali sambungan solder yang baik dan membedakannya dari 5 jenis cacat umum langsung di perangkat tanpa koneksi internet.
- **Pemeriksaan Awal Kualitas Foto:** Membantu menyaring foto yang terlalu buram, terlalu silau, atau latar yang bukan sambungan solder (seperti jalur tembaga dan kaki komponen panjang).
- **Koreksi Manual:** Hasil klasifikasi pada setiap titik solder bisa dicek ulang dan diubah manual bila ada kekeliruan deteksi.
- **Riwayat & Laporan Lokal:** Menyimpan riwayat pemeriksaan di perangkat, menampilkan ringkasan jenis cacat terbanyak, serta mengekspor laporan ke format CSV dan PDF.
- **Dua Bahasa:** Mendukung antarmuka Bahasa Inggris (bawaan) dan Bahasa Indonesia.

---

## Jenis Sambungan yang Dikenali

| Kode | Status | Penjelasan |
| :--- | :---: | :--- |
| `PASS_NORMAL` | `PASS` | Sambungan solder rapi, berbentuk cekung bersih menutupi pin dan pad |
| `D1_BRIDGE` | `FAIL` | Timah menyambung tidak sengaja di antara dua pin/pad berdekatan |
| `D2_COLD` | `FAIL` | Solder dingin — tampak kusam, kasar, atau retak |
| `D3_INSUFFICIENT` | `FAIL` | Timah terlalu sedikit sehingga pin/pad tidak tertutup sempurna |
| `D4_EXCESS` | `FAIL` | Timah terlalu banyak dan menggembung menutupi bentuk pin |
| `D5_PINHOLE` | `FAIL` | Terdapat lubang atau rongga kecil pada permukaan solder |
| `NON_SOLDER` | Disaring | Bukan titik solder (kaki komponen panjang, jalur tembaga, bodi komponen, latar meja) |

---

## Cara Menjalankan & Menguji

```bash
# 1. Pasang dependensi
flutter pub get

# 2. Cek analisis kode statis
flutter analyze --no-pub

# 3. Jalankan pengujian lokal
flutter test --no-pub --reporter expanded
```

---

<details>
<summary><strong>Detail Teknis, Arsitektur Model & Hasil Pengujian Dataset</strong></summary>

### Model Klasifikasi (`Soldy-Net-V7`)
- Menggunakan ekstraksi 80 fitur citra (kecerahan, gradien lokal, pola cincin konsentris, harmonik angular, dan konsistensi area sekitar solder-mask) yang diimplementasikan di [`ai_training/soldy_features.py`](ai_training/soldy_features.py) dan [`lib/services/ai/solder_model_engine.dart`](lib/services/ai/solder_model_engine.dart).
- **Tahap 1 (Penyaring Titik Solder / Head A):** Gabungan 2 MLP (`80 -> 128 -> 64 -> 2`) dan 28 ExtraTrees pada ambang `0.45` untuk memisahkan titik solder dari non-solder.
- **Tahap 2 (Klasifikasi 6 Kelas / Head B):** Gabungan 2 MLP (`80 -> 160 -> 80 -> 6`) dan 40 ExtraTrees yang diekspor ke JSON ([`assets/models/soldy_v7_model.json`](assets/models/soldy_v7_model.json)) agar bisa berjalan langsung di Dart tanpa pustaka biner tambahan.

### Hasil Pengujian pada Dataset Publik
Dataset latih dan uji dikurasi dari kumpulan foto PCB sumber terbuka (`PCBSPDefect`, `zhouyongbing`, `keremberke`, `ParsaVictor`, `AndyLiu`, `furkanulger`, `rltjr_bare_pcb`, dan tekstur `dtd_negatives`):
- **Uji potongan gambar (*held-out patch*):** Head A `97,71%` akurasi (`N = 3.882`); Head B 6-kelas `94,76%` akurasi / Macro-F1 `87,37%` (`N = 2.865`).
- **Uji papan utuh (*held-out full-board* pada 10 papan `zhouyongbing`, ambang `0.45`):** recall titik `57/66` (`86,4%`), ketepatan kelas `51/57` (`89,5%`), false positive `0/300` pada PCB kosong tanpa solder (`9/454` pada tekstur DTD).

### Struktur Repositori
```text
├── lib/           # Kode aplikasi Flutter (UI, layanan kamera, inferensi, basis data SQLite)
├── assets/
│   ├── branding/  # Ikon dan aset grafis aplikasi
│   └── models/    # Bobot model JSON, metadata, dan labels.txt
├── test/          # Pengujian unit, widget, screenshot, dan fixture PCB
├── ai_training/   # Skrip Python untuk ekstraksi fitur, penyusunan dataset, dan pelatihan ulang
└── design/        # Sumber desain antarmuka
```

Untuk melatih ulang model atau menjalankan validasi Python secara offline, lihat [`ai_training/README.md`](ai_training/README.md).

</details>

<details>
<summary><strong>English Summary</strong></summary>

**SolderLab** is an offline Flutter Android prototype for inspecting PCB solder joints with a phone camera. It classifies normal joints against five common defect types (`bridge`, `cold`, `insufficient`, `excess`, `pinhole`), supports manual per-joint review, keeps local SQLite inspection history, and exports CSV/PDF reports.

- **Scope:** Built as an educational prototype trained on curated open-source PCB datasets—not a replacement for industrial AOI equipment. Real-world results depend heavily on lighting, focus, and framing.
- **Retraining & Evaluation:** See [`ai_training/README.md`](ai_training/README.md).

</details>
