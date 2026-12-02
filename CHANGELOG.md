# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.2-beta.1] - 2026-12-02

### Added
- MIT `LICENSE`, `CHANGELOG.md`, and GitHub Actions CI workflow (`.github/workflows/flutter_ci.yml`) running `flutter analyze` and `flutter test`.
- `Soldy-Net-V7` two-head pure-Dart classifier (80-dimensional feature extraction, Head A solder gate + Head B 6-class defect classifier) trained on curated open-source PCB datasets.
- Live camera pre-scan screening, optical quality checks (sharpness, brightness/glare, uncut lead rejection), manual per-joint verification, SQLite v5 history with Pareto chart, and CSV/PDF report export.
- Unit, widget, screenshot, isolate performance, and anonymized PCB fixture test suites.

### Changed
- Rebranded application and repository to **SolderLab** with English (`en`, default) and Indonesian (`id`) localization.
- Standardized `README.md` and repository metadata to English-first technical documentation guidelines with upfront scope and limitations.
- Hardened Android release build configuration (R8 rules, `FileProvider` export, adaptive icons, and temporary staging cleanup).

### Removed
- Obsolete legacy v6 model weights, outdated preview renders, and unused sample fixtures.
