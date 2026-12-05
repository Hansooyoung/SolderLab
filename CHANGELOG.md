# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- **Post-save inspection & joint persistence (`InspectionResultScreen`, `InspectionRepository`):** Refresh `_currentInspection` from SQLite after saving so permanent image paths and joint row IDs stay synced; support `(inspection_id, joint_index)` fallback in `updateInspectionReview` and block rework/rescan navigation if saving fails.
- **Navigation & state consistency (`CameraScanScreen`, `HistoryScreen`, `IpcStandardScreen`, `DashboardScreen`, `InspectionDetailScreen`):** Replace suspended camera routes via `CameraRescanRequest` instead of nesting stacked camera screens; sync `HistoryScreen` search input across tab switches and guard double CSV exports; add back buttons & proper bottom spacing when `HistoryScreen`/`IpcStandardScreen` open standalone; use amber styling for `UNCERTAIN` inspection banners and wrap Detail PDF/DB overrides in error handling; fix singular/plural EN dashboard metrics and `item.id` null checks.
- **Lifecycle & widget safety (`SettingsScreen`, `AnimatedSparkline`, `NormalizedBoundingBox`, `SoldyBackgroundWorker`, `SolderLocalizerService`, `JointReviewScreen`):** Move `_OperatorNameDialog` controller disposal into dialog `State.dispose` to prevent post-pop controller-disposed assertions; guard zero-width/non-finite sparklines and `Size.zero` bounding-box conversions; reset/clean worker ports if isolate spawn or execution fails; keep edge solder candidates inside frame bounds in live analysis; enforce `maxJointsPerScan` cap with feedback on manual tap additions.
- **SVG & Android polish (`app_icon*.svg`, `MainActivity.kt`, Android launch resources):** Replace unsupported `<feDropShadow>` SVG filter tags with native layered shapes (eliminating `flutter_svg` warnings); bound shared export copies in `filesDir/exports`; unify Warm Eggshell `#FAF8EE` splash background across light and dark themes.
- **Repository query alignment (`InspectionRepository`):** Escape SQL `LIKE` `%`/`_`/`\` wildcards and match legacy `LULUS`/`REWORK` status rows under `PASS`/`FAIL` filters.

### Added
- `lib/presentation/widgets/inspection_shared_widgets.dart` deduplicating manual joint override sheets and zoom dialogs across result/detail screens.
- `test/audit_regression_test.dart` (11 unit/migration/widget regression tests) and upgraded `test/widget_test.dart` full Splash-to-Home boot check plus isolated per-suite temporary directories.

### Removed
- Unused prototype screen drafts (`lib/presentation/prototypes/figcraft_*.dart`), unused UI helper widgets (`pillowy_card.dart`, `wavy_header.dart`), and unused `csv` dependency from `pubspec.yaml`.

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
