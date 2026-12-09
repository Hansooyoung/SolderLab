# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- **Concurrency & lifecycle hardening (`AppDatabase`, `HistoryScreen`, `InspectionResultScreen`, `InspectionDetailScreen`):** Guard `_openingDatabase` reset in `AppDatabase.database` by `identical(_openingDatabase, openFuture)` so closing during an in-flight open cannot clear a newer concurrent open; add `_isExportingPdf` re-entrancy locks and disabled-button feedback on both Result and Detail PDF exports; guard post-`await` `ref.invalidate` calls in `HistoryScreen` and `InspectionDetailScreen` with `mounted` and clear `_dismissedIds` entries after `inspectionsListProvider` refreshes cleanly.
- **ML ensemble & annotation graphics safety (`SolderModelEngine`, `AiInferenceService`):** Guard empty `mlps`/`trees` lists in `SoldyHeadPayload.predictRaw` and `SolderModelMetadata._predictSoldyV6` with automatic weight renormalization to prevent `NaN` propagation; expand `_drawAnnotationBox` outer stroke symmetrically along all four edges.
- **Localization, OS permissions & Android build parity (`AppStrings`, `AnimatedSparkline`, `CameraScanScreen`, `PermissionScreen`, `SoldyAvatarAnimated`, `MainActivity.kt`, `ExportService`, Android manifests):** Translate `'indonesianSubtitle'` EN entry cleanly; route `AnimatedSparkline` through `sparklineNeed2Days`; localize `CameraScanScreen` Flash/mode tooltips and make `SoldyAvatarAnimated` accessibility label EN-clean; verify live Android `CAMERA` runtime permission via `PermissionScreen.isCameraAccessReady` before entering camera scan; clear staged `filesDir/exports` copies via `MainActivity` `clearShareExports` during `ExportService.clearExports()`; scope `INTERNET` manifest removal to `android/app/src/release/AndroidManifest.xml`, mark `android.hardware.camera.any` `required="false"`, and unify `NormalTheme` window background with `@color/splash_background`.

### Added
- Regression tests 11–14 in `test/coverage_hardening_test.dart` covering `AppDatabase.close()` open race recovery, empty-ensemble `SoldyHeadPayload`/`SolderModelEngine` prediction safety, `HistoryScreen` swipe-delete error rollback & unmounted safety, double-tap PDF export locks, `AnimatedSparkline`/`AppStrings` localization, and Android release manifest configuration.
- **Post-save inspection & joint persistence (`InspectionResultScreen`, `InspectionRepository`):** Refresh `_currentInspection` from SQLite after saving so permanent image paths and joint row IDs stay synced; guard concurrent save/override operations; isolate per-joint crop copy failures so remaining joints are preserved; chunk batch joint queries in groups of 500 IDs to avoid SQLite variable limits (>999 rows); support `(inspection_id, joint_index)` fallback in `updateInspectionReview` and block rework/rescan navigation if saving fails.
- **Navigation, dismissible & state consistency (`CameraScanScreen`, `DashboardScreen`, `HistoryScreen`, `IpcStandardScreen`, `InspectionDetailScreen`, `LocaleNotifier`):** Isolate Dashboard `recentInspectionsProvider` from active History tab filter/search state; remove swiped `HistoryScreen` items synchronously on `Dismissible.onDismissed` with rollback on DB error; prevent `LocaleNotifier` startup DB load from overwriting an earlier `setLocale`; guard paused/backgrounded `CameraScanScreen` lifecycle during async controller init; replace stacked camera routes via `CameraRescanRequest`; add `isStandalone` back buttons & error handling on Detail PDF/DB loads; fix singular/plural EN grammar on Dashboard, Result, and Statistics screens.
- **Rendering, canvas & widget safety (`BoundingBoxOverlay`, `JointReviewScreen`, `SettingsScreen`, `AnimatedSparkline`, `NormalizedBoundingBox`, `SoldyBackgroundWorker`, `SolderLocalizerService`, `ExportService`):** Add value equality to `NormalizedBoundingBox` and pass immutable lists in `JointReviewScreen` so manual reticle updates always repaint; clamp edge label badges and wire `onBoxTapped` in `BoundingBoxOverlay`; guard `ExportService.escapeCsvCell` for `-NaN`/`-Infinity`; guard negative/invalid UV strides in live YUV420 analysis; make `SettingsScreen` staging cleanup recursive; add `errorBuilder` fallbacks to file-backed `Image.file` previews; keep dialog controller disposal & worker isolate error cleanup safe.
- **SVG & Android polish (`app_icon*.svg`, `MainActivity.kt`, Android launch resources):** Replace unsupported `<feDropShadow>` SVG filter tags with native layered shapes (eliminating `flutter_svg` warnings); bound shared export copies in `filesDir/exports`; unify Warm Eggshell `#FAF8EE` splash background across light and dark themes.
- **Repository query alignment (`InspectionRepository`):** Escape SQL `LIKE` `%`/`_`/`\` wildcards, match legacy `LULUS`/`REWORK` status rows under `PASS`/`FAIL` filters, and filter zero-joint days cleanly in SQL trend queries.

### Added
- `lib/presentation/widgets/inspection_shared_widgets.dart` deduplicating manual joint override sheets and zoom dialogs across result/detail screens.
- `test/audit_regression_test.dart` and `test/coverage_hardening_test.dart` covering audited runtime, SQLite migrations (`v1..v4 -> v5`), >1,000-row chunked queries, `SoldyBackgroundWorker` isolate execution, CSV/PDF export guards, localization race protection, swipe-to-delete, and rework flows, plus hardened isolation across all existing suites.

### Removed
- 28 unreferenced legacy icon, cover, and branding assets (`assets/icons/*.svg`, duplicate `assets/branding/*` drafts, and `assets/images/**`), retaining `assets/branding/app_icon.{png,svg}`, `assets/branding/solderlab_app_cover.png` (GitHub README banner), and `assets/models/{soldy_v7_model.json,model_metadata.json,labels.txt}`.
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
