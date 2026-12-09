import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:solderlab/core/animations/anim_kit.dart';
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/localization/app_strings.dart';
import 'package:solderlab/core/localization/locale_provider.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/core/utils/image_quality_checker.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/presentation/providers/inspection_providers.dart';
import 'package:solderlab/presentation/screens/history_screen.dart';
import 'package:solderlab/presentation/screens/inspection_detail_screen.dart';
import 'package:solderlab/presentation/screens/inspection_result_screen.dart';
import 'package:solderlab/presentation/screens/joint_review_screen.dart';
import 'package:solderlab/presentation/screens/main_navigation_scaffold.dart';
import 'package:solderlab/presentation/screens/permission_screen.dart';
import 'package:solderlab/presentation/screens/settings_screen.dart';
import 'package:solderlab/presentation/screens/statistics_screen.dart';
import 'package:solderlab/presentation/screens/workstation_setup_screen.dart';
import 'package:solderlab/presentation/widgets/bounding_box_overlay.dart';
import 'package:solderlab/presentation/widgets/inspection_shared_widgets.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_model_engine.dart';
import 'package:solderlab/services/export/export_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempDocDir = Directory.systemTemp.createTempSync('solderlab_hardening_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async {
      return tempDocDir.path;
    });
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      if (tempDocDir.existsSync()) {
        tempDocDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Future<void> resetDatabaseTables() async {
    await AppDatabase.instance.close();
    final db = await AppDatabase.instance.database;
    await db.delete('inspection_joints');
    await db.delete('inspections');
    await db.insert(
      'app_settings',
      {'setting_key': 'app_locale', 'setting_value': 'en'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  group('Audit Coverage & Deep Edge-Case Hardening', () {
    test('1. NormalizedBoundingBox value equality & ImageQualityChecker edge bounds', () {
      const a = NormalizedBoundingBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4);
      const b = NormalizedBoundingBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4);
      const c = NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.3, height: 0.4);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));

      final tinyImg = img.Image(width: 8, height: 8);
      img.fill(tinyImg, color: img.ColorRgb8(120, 120, 120));
      final tinyRes = ImageQualityChecker.evaluateImage(tinyImg);
      expect(tinyRes.isAcceptable, isTrue);
      expect(tinyRes.blurScore, equals(100.0));

      final brightImg = img.Image(width: 64, height: 64);
      img.fill(brightImg, color: img.ColorRgb8(245, 245, 245));
      final brightId = ImageQualityChecker.evaluateImage(brightImg, locale: 'id');
      expect(brightId.statusCode, equals('TOO_BRIGHT'));
      expect(brightId.message, contains('Silau'));

      final flatImg = img.Image(width: 64, height: 64);
      img.fill(flatImg, color: img.ColorRgb8(120, 120, 120));
      final blurId = ImageQualityChecker.evaluateImage(flatImg, locale: 'id');
      expect(blurId.statusCode, equals('BLURRY'));
      expect(blurId.message, contains('buram'));
    });

    testWidgets('2. BoundingBoxOverlay clamps top-edge labels and dispatches onBoxTapped', (tester) async {
      int? tappedIdx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 200,
                child: BoundingBoxOverlay(
                  boxes: const [
                    NormalizedBoundingBox(x: 0.0, y: 0.0, width: 0.3, height: 0.3),
                    NormalizedBoundingBox(x: 0.6, y: 0.6, width: 0.35, height: 0.35),
                  ],
                  onBoxTapped: (idx) => tappedIdx = idx,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final origin = tester.getTopLeft(find.byType(BoundingBoxOverlay));
      await tester.tapAt(origin + const Offset(150, 150));
      await tester.pump();
      expect(tappedIdx, equals(1));
    });

    test('3. LocaleNotifier startup race safety, toggleLocale, and invalid locale guard', () async {
      await resetDatabaseTables();
      final container = ProviderContainer();
      addTearDown(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('app_locale', 'en');
        container.dispose();
      });

      // Immediately override locale BEFORE microtask _loadPersistedLocale finishes DB read ('en')
      container.read(localeProvider);
      container.read(localeProvider.notifier).setLocale('id');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(container.read(localeProvider), equals('id'));

      // Invalid locale ignored
      container.read(localeProvider.notifier).setLocale('fr');
      expect(container.read(localeProvider), equals('id'));

      // Fresh ProviderContainer loads persisted 'id', then toggle back to 'en'
      final fresh = ProviderContainer();
      addTearDown(fresh.dispose);
      fresh.read(localeProvider);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(fresh.read(localeProvider), equals('id'));

      fresh.read(localeProvider.notifier).toggleLocale();
      expect(fresh.read(localeProvider), equals('en'));
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });

    testWidgets('4. DashboardScreen stays populated even when HistoryScreen filters/searches empty', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        await resetDatabaseTables();
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-DASH-ISO',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 2,
          passCount: 2,
          failCount: 0,
          uncertainCount: 0,
          overallResult: AppConstants.statusPass,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 35,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: const [
            InspectionJointModel(
              jointIndex: 1,
              bbox: NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1),
              result: AppConstants.statusPass,
              defectTypeId: 1,
              confidence: 0.97,
            ),
            InspectionJointModel(
              jointIndex: 2,
              bbox: NormalizedBoundingBox(x: 0.5, y: 0.2, width: 0.1, height: 0.1),
              result: AppConstants.statusPass,
              defectTypeId: 1,
              confidence: 0.95,
            ),
          ],
        ));
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MainNavigationScaffold(initialIndex: 3)),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 450));

      // Filter History to something that matches 0 rows
      await tester.tap(find.text('REWORK'));
      await tester.enterText(find.byType(TextField), 'NONEXISTENT_FILTER_999');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('#SL-DASH-ISO'), findsNothing);

      // Switch back to Home -> Recent Inspections on Dashboard must STILL display #SL-DASH-ISO!
      await tester.tap(find.text('Home'));
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (find.text('1 Board').evaluate().isNotEmpty && find.text('#SL-DASH-ISO').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump(const Duration(milliseconds: 950));

      expect(find.text('#SL-DASH-ISO'), findsOneWidget);
      expect(find.text('1 Board'), findsOneWidget);
    });

    test('5. InspectionRepository handles >1000 rows chunking, missing crops, delete cleanup & rework cascade', () async {
      await resetDatabaseTables();
      final db = await AppDatabase.instance.database;
      final repo = InspectionRepository(dbProvider: AppDatabase.instance);

      // Insert 1,020 lightweight inspections directly to exercise chunked joint batch loading (> 999 SQL vars)
      final now = DateTime.now().toIso8601String();
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int i = 0; i < 1020; i++) {
          batch.insert('inspections', {
            'inspection_code': 'SL-BULK-$i',
            'inspected_at': now,
            'board_type': AppConstants.boardGeneralPcb,
            'total_joints': 1,
            'pass_count': 1,
            'fail_count': 0,
            'uncertain_count': 0,
            'overall_result': 'PASS',
            'image_path': '',
            'model_version': AppConstants.defaultModelVersion,
            'total_inference_time_ms': 10,
            'image_quality_status': 'OPTIMAL',
            'manual_review_status': 0,
          });
        }
        await batch.commit(noResult: true);
      });

      final all = await repo.getInspections(limit: null);
      expect(all.length, equals(1020));
      final noJoints = await repo.getInspections(limit: 5, loadJoints: false);
      expect(noJoints.length, equals(5));
      expect(noJoints.every((e) => e.joints.isEmpty), isTrue);

      await resetDatabaseTables();

      // saveInspection with missing staging crop preserves all joints & deleteInspection removes files + sets child parent NULL
      final stagingDir = Directory(p.join(tempDocDir.path, 'qc_staging'))..createSync(recursive: true);
      final stagedFull = File(p.join(stagingDir.path, 'parent_full.jpg'))..writeAsBytesSync([1, 2, 3]);
      final parentId = await repo.saveInspection(InspectionModel(
        inspectionCode: 'SL-PARENT-01',
        inspectedAt: '2026-12-01T10:00:00',
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: 2,
        passCount: 1,
        failCount: 1,
        uncertainCount: 0,
        overallResult: AppConstants.statusFail,
        imagePath: stagedFull.path,
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 40,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: [
          InspectionJointModel(
            jointIndex: 1,
            bbox: const NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.1, height: 0.1),
            result: AppConstants.statusFail,
            defectTypeId: 2,
            confidence: 0.9,
            cropImagePath: p.join(stagingDir.path, 'does_not_exist_crop.jpg'),
          ),
          const InspectionJointModel(
            jointIndex: 2,
            bbox: NormalizedBoundingBox(x: 0.3, y: 0.1, width: 0.1, height: 0.1),
            result: AppConstants.statusPass,
            defectTypeId: 1,
            confidence: 0.95,
          ),
        ],
      ));
      final savedParent = await repo.getInspectionById(parentId);
      expect(savedParent, isNotNull);
      expect(savedParent!.joints.length, equals(2));
      expect(File(savedParent.imagePath).existsSync(), isTrue);

      final childId = await repo.saveInspection(InspectionModel(
        inspectionCode: 'SL-CHILD-01',
        inspectedAt: '2026-12-02T10:00:00',
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: 0,
        passCount: 0,
        failCount: 0,
        uncertainCount: 0,
        overallResult: AppConstants.statusUncertain,
        imagePath: '',
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 12,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        isRework: true,
        parentInspectionId: parentId,
      ));

      // Zero-joint day ignored by yield trend; days <= 0 returns empty
      expect(await repo.getDailyYieldTrend(days: 0), isEmpty);
      expect(await repo.getDailyYieldTrend(days: 7), equals([50.0]));

      await repo.deleteInspection(parentId);
      expect(await repo.getInspectionById(parentId), isNull);
      expect(File(savedParent.imagePath).existsSync(), isFalse);
      final childAfter = await repo.getInspectionById(childId);
      expect(childAfter, isNotNull);
      expect(childAfter!.isRework, isTrue);
      expect(childAfter.parentInspectionId, isNull);
    });

    test('6. AppDatabase migrations v2->v5, v3->v5, v4->v5 preserve rows and upgrade metadata', () async {
      for (final startVersion in [2, 3, 4]) {
        final dbPath = p.join(tempDocDir.path, 'legacy_v${startVersion}_upgrade.db');
        if (File(dbPath).existsSync()) File(dbPath).deleteSync();

        final legacyDb = await openDatabase(
          dbPath,
          version: startVersion,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE defect_types (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                defect_code TEXT NOT NULL UNIQUE,
                defect_name TEXT NOT NULL,
                description TEXT NOT NULL,
                category TEXT NOT NULL,
                quality_status TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE model_information (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                model_name TEXT NOT NULL,
                version TEXT NOT NULL UNIQUE,
                model_path TEXT NOT NULL,
                input_dimensions TEXT NOT NULL DEFAULT '224x224x3',
                training_date TEXT NOT NULL,
                model_checksum TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1
              )
            ''');
            await db.execute('''
              CREATE TABLE inspections (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                inspection_code TEXT NOT NULL UNIQUE,
                inspected_at TEXT NOT NULL,
                board_type TEXT NOT NULL DEFAULT 'GENERAL_PCB',
                total_joints INTEGER NOT NULL DEFAULT 1,
                pass_count INTEGER NOT NULL DEFAULT 0,
                fail_count INTEGER NOT NULL DEFAULT 0,
                uncertain_count INTEGER NOT NULL DEFAULT 0,
                overall_result TEXT NOT NULL,
                image_path TEXT NOT NULL,
                model_version TEXT NOT NULL,
                total_inference_time_ms INTEGER NOT NULL,
                image_quality_status TEXT NOT NULL DEFAULT 'OPTIMAL',
                notes TEXT,
                manual_review_status INTEGER NOT NULL DEFAULT 0,
                is_rework INTEGER NOT NULL DEFAULT 0,
                parent_inspection_id INTEGER
              )
            ''');
            await db.execute('''
              CREATE TABLE inspection_joints (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                inspection_id INTEGER NOT NULL,
                joint_index INTEGER NOT NULL,
                bbox_x REAL NOT NULL,
                bbox_y REAL NOT NULL,
                bbox_w REAL NOT NULL,
                bbox_h REAL NOT NULL,
                result TEXT NOT NULL,
                defect_type_id INTEGER,
                confidence REAL NOT NULL,
                crop_image_path TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE app_settings (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                setting_key TEXT NOT NULL UNIQUE,
                setting_value TEXT NOT NULL
              )
            ''');
            await db.insert('inspections', {
              'inspection_code': 'SL-KEEP-V$startVersion',
              'inspected_at': '2026-11-01T00:00:00',
              'board_type': 'GENERAL_PCB',
              'total_joints': 1,
              'pass_count': 1,
              'fail_count': 0,
              'uncertain_count': 0,
              'overall_result': 'PASS',
              'image_path': '',
              'model_version': 'Old-Model',
              'total_inference_time_ms': 25,
              'image_quality_status': 'OPTIMAL',
              'manual_review_status': 0,
            });
            await db.insert('app_settings', {
              'setting_key': 'confidence_threshold',
              'setting_value': startVersion <= 2 ? '0.40' : '0.65',
            });
            await db.insert('app_settings', {
              'setting_key': 'active_model_version',
              'setting_value': 'Old-Model',
            });
          },
        );
        await legacyDb.close();

        await AppDatabase.instance.close();
        AppDatabase.customDbName = dbPath;
        try {
          final upgraded = await AppDatabase.instance.database;
          final rows = await upgraded.query('inspections', where: 'inspection_code = ?', whereArgs: ['SL-KEEP-V$startVersion']);
          expect(rows.length, equals(1));
          final repo = InspectionRepository(dbProvider: AppDatabase.instance);
          expect(
            await repo.getStringSetting('confidence_threshold', ''),
            equals(startVersion <= 2 ? '0.50' : '0.65'),
          );
          expect(await repo.getStringSetting('active_model_version', ''), equals(AppConstants.defaultModelVersion));
        } finally {
          await AppDatabase.instance.close();
          try {
            await databaseFactory.deleteDatabase(dbPath);
          } catch (_) {}
          AppDatabase.customDbName = inMemoryDatabasePath;
        }
      }
    });

    test('7. ExportService sanitizes non-finite CSV values, prunes & clears exports, and builds Indonesian PDFs', () async {
      await ExportService.clearExports();
      expect(ExportService.escapeCsvCell(null), equals('""'));
      expect(ExportService.escapeCsvCell('-NaN'), equals('"\'-NaN"'));
      expect(ExportService.escapeCsvCell('-Infinity'), equals('"\'-Infinity"'));
      expect(ExportService.escapeCsvCell('\r\n=1+1'), equals('"\'\r\n=1+1"'));
      expect(ExportService.escapeCsvCell('-3.14'), equals('"-3.14"'));

      final emptyJointsInsp = InspectionModel(
        inspectionCode: 'SL/A:B*?',
        inspectedAt: '2026-12-06T08:00:00',
        boardType: AppConstants.boardCustom,
        totalJoints: 0,
        passCount: 0,
        failCount: 0,
        uncertainCount: 0,
        overallResult: AppConstants.statusUncertain,
        imagePath: '',
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 18,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
      );

      final csv1 = await ExportService.exportToCsv([emptyJointsInsp], locale: 'id');
      expect(File(csv1).readAsStringSync(), contains('"Papan Kustom"'));

      await Future<void>.delayed(const Duration(milliseconds: 10));
      final pdfId = await ExportService.exportInspectionToPdf(emptyJointsInsp, locale: 'id');
      expect(p.basename(pdfId), equals('Laporan_SL_A_B__.pdf'));
      expect(File(pdfId).existsSync(), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      await ExportService.exportInspectionToPdf(emptyJointsInsp, locale: 'en');
      await ExportService.pruneExports(keepLatest: 1);
      final remaining = Directory(p.join(tempDocDir.path, 'exports')).listSync().whereType<File>().toList();
      expect(remaining.length, equals(1));

      final cleared = await ExportService.clearExports();
      expect(cleared, equals(1));
      expect(await ExportService.clearExports(), equals(0));
    });

    test('8. SoldyBackgroundWorker runs precheck, inspection with progress, live frames, and fails pending on dispose', () async {
      final meta = await SolderModelMetadata.load();
      final defects = await InspectionRepository(dbProvider: AppDatabase.instance).getAllDefectTypes();
      final worker = SoldyBackgroundWorker(metadata: meta);
      final aiService = AIInferenceService(
        defectTypes: defects,
        modelEngine: SolderModelEngine(metadata: meta),
        worker: worker,
      );

      final boardBytes = File('test/fixtures/clean_tht_board_normal.jpg').readAsBytesSync();
      final precheck = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: boardBytes,
        stagingDirPath: p.join(tempDocDir.path, 'qc_staging'),
        metadata: meta,
        worker: worker,
      );
      expect(precheck.isQualityPass, isTrue);
      expect(precheck.detectedBoxes, isNotEmpty);

      final progressEvents = <(int, int)>[];
      final res = await aiService.processMultiJointInspection(
        rawImageBytes: boardBytes,
        jointBoxes: precheck.detectedBoxes.take(3).toList(),
        onProgress: (done, total) => progressEvents.add((done, total)),
      );
      expect(res.isQualityPass, isTrue);
      expect(res.inspection?.joints, isNotEmpty);
      expect(progressEvents.length, greaterThanOrEqualTo(2));

      final live = await worker.analyzeLiveFrame(
        yPlaneBytes: Uint8List(48 * 48),
        width: 48,
        height: 48,
        bytesPerRow: -1,
      );
      expect(live.boxes, isEmpty);

      await worker.dispose();
      await expectLater(
        () => worker.analyzeLiveFrame(
          yPlaneBytes: Uint8List(48 * 48),
          width: 48,
          height: 48,
          bytesPerRow: 48,
        ),
        throwsStateError,
      );
    });

    testWidgets('9. InspectionResultScreen rework flow & unsaved staging cleanup vs corrupted image safety', (tester) async {
      await tester.runAsync(resetDatabaseTables);
      final stagingDir = Directory(p.join(tempDocDir.path, 'qc_staging'))..createSync(recursive: true);
      final stagedUnsavedImg = File(p.join(stagingDir.path, 'pcb_result_unsaved.jpg'))..writeAsBytesSync([9, 8, 7]);
      final stagedUnsavedCrop = File(p.join(stagingDir.path, 'joint_unsaved_1.jpg'))..writeAsBytesSync([9, 8, 7]);

      final unsavedRes = MultiSolderInferenceResult(
        isQualityPass: true,
        qualityMessage: 'OPTIMAL',
        annotatedImagePath: stagedUnsavedImg.path,
        totalLatencyMs: 20,
        inspection: InspectionModel(
          inspectionCode: 'SL-UNSAVED-01',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 0,
          failCount: 1,
          uncertainCount: 0,
          overallResult: AppConstants.statusFail,
          imagePath: stagedUnsavedImg.path,
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 20,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: [
            InspectionJointModel(
              jointIndex: 1,
              bbox: const NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1),
              result: AppConstants.statusFail,
              defectTypeId: 2,
              confidence: 0.85,
              cropImagePath: stagedUnsavedCrop.path,
            ),
          ],
        ),
      );

      CameraRescanRequest? poppedRequest;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    poppedRequest = await Navigator.push<CameraRescanRequest>(
                      ctx,
                      MaterialPageRoute(builder: (_) => InspectionResultScreen(result: unsavedRes)),
                    );
                  },
                  child: const Text('OPEN_RES'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_RES'));
      await tester.pumpAndSettle();
      // Corrupted JPEG bytes must render broken image placeholder cleanly without uncaught exception
      expect(tester.takeException(), isNull);

      // Tap Rework Scan -> auto-saves then pops CameraRescanRequest(isRework: true)
      await tester.tap(find.text('Rework Scan'));
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (poppedRequest != null) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(poppedRequest, isNotNull);
      expect(poppedRequest!.isRework, isTrue);
      expect(poppedRequest!.parentInspectionId, greaterThan(0));
      expect(poppedRequest!.boardType, equals(AppConstants.boardGeneralPcb));
    });

    testWidgets('10. JointReviewScreen Reset Points/broken image & Workstation/Settings persistence & History CSV empty guard', (tester) async {
      await tester.runAsync(resetDatabaseTables);
      final missingImg = p.join(tempDocDir.path, 'missing_board.jpg');
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // A. JointReviewScreen broken-image fallback + Reset Points
      final boardDir = Directory(p.join(tempDocDir.path, 'rev_tmp'))..createSync(recursive: true);
      final validImg = img.Image(width: 200, height: 200);
      img.fill(validImg, color: img.ColorRgb8(40, 100, 60));
      final validFile = File(p.join(boardDir.path, 'board.png'))..writeAsBytesSync(img.encodePng(validImg));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: JointReviewScreen(
              imagePath: missingImg,
              initialBoxes: const [NormalizedBoundingBox(x: 0.4, y: 0.4, width: 0.1, height: 0.1)],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Unable to load captured PCB image.'), findsOneWidget);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: JointReviewScreen(
              imagePath: validFile.path,
              initialBoxes: const [NormalizedBoundingBox(x: 0.4, y: 0.4, width: 0.1, height: 0.1)],
            ),
          ),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(Image)) - const Offset(60, 60));
      await tester.pumpAndSettle();
      expect(find.text('2 PADS'), findsOneWidget);

      await tester.tap(find.byTooltip('Reset Points'));
      await tester.pumpAndSettle();
      expect(find.text('1 PAD'), findsOneWidget);

      // B. SettingsScreen nested cache cleanup & persistence across fresh mount
      final nestedStaging = Directory(p.join(tempDocDir.path, 'qc_staging', 'nested'))..createSync(recursive: true);
      final nestedFile = File(p.join(nestedStaging.path, 'stale.jpg'))..writeAsBytesSync([1, 2, 3, 4]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Clear'), 200);
      await tester.ensureVisible(find.text('Clear'));
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (!nestedFile.existsSync()) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      expect(nestedFile.existsSync(), isFalse);

      // Persist confidence threshold and verify fresh SettingsScreen reloads it
      await tester.runAsync(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('confidence_threshold', '0.75');
      });
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restarted,
          child: MaterialApp(key: UniqueKey(), home: const SettingsScreen(key: ValueKey('restarted_settings'))),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.text('75%').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);

      // C. HistoryScreen empty CSV export guard & InspectionDetailScreen not-found fallback
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restarted,
          child: MaterialApp(key: UniqueKey(), home: const HistoryScreen(isStandalone: true)),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Export All History (CSV)'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('No inspection history available to export.'), findsOneWidget);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restarted,
          child: MaterialApp(key: UniqueKey(), home: const InspectionDetailScreen(inspectionId: 999999)),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.text('Inspection record not found.'), findsOneWidget);

      // D. WorkstationSetupScreen permission redirect + StatisticsScreen singular '1 Joint' grammar
      await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        await repo.setPermissionGranted(false);
        await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-STAT-ONE',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 0,
          failCount: 1,
          uncertainCount: 0,
          overallResult: AppConstants.statusFail,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 22,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: const [
            InspectionJointModel(
              jointIndex: 1,
              bbox: NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1),
              result: AppConstants.statusFail,
              defectTypeId: 2,
              confidence: 0.9,
            ),
          ],
        ));
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restarted,
          child: MaterialApp(key: UniqueKey(), home: const StatisticsScreen()),
        ),
      );
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (find.text('1 Joint').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump(const Duration(milliseconds: 950));
      expect(find.text('1 Joint'), findsOneWidget);

      // WorkstationSetupScreen -> Permission redirect when permissions_granted == false
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: restarted,
          child: MaterialApp(key: UniqueKey(), home: const WorkstationSetupScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Start Solder Inspection'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.text('Device Permissions'), findsOneWidget);
      expect(find.byType(PermissionScreen), findsOneWidget);
    });

    test('11. AppDatabase close race safety & empty-ensemble SoldyHeadPayload fallback', () async {
      await AppDatabase.instance.close();
      final raceOpen = AppDatabase.instance.database;
      final closeFuture = AppDatabase.instance.close();
      Object? openErr;
      try {
        await raceOpen;
      } catch (e) {
        openErr = e;
      }
      await closeFuture;
      if (openErr != null) {
        expect(openErr, isA<StateError>());
      }

      final f1 = AppDatabase.instance.database;
      final f2 = AppDatabase.instance.database;
      final dbs = await Future.wait([f1, f2]);
      expect(identical(dbs[0], dbs[1]), isTrue);
      expect(dbs[0].isOpen, isTrue);

      final zeroFeat = Float32List(4);
      final rfOnlyHead = SoldyHeadPayload(
        classes: const ['A', 'B'],
        mlpWeight: 0.75,
        threshold: 0.5,
        mean: Float32List(4),
        std: Float32List.fromList([1, 1, 1, 1]),
        mlps: const [],
        trees: const [
          [
            [1.0, 0.25, 0.75],
          ],
        ],
      );
      final rfPred = rfOnlyHead.predictRaw(zeroFeat);
      expect(rfPred[0], closeTo(0.25, 1e-6));
      expect(rfPred[1], closeTo(0.75, 1e-6));

      final emptyBothHead = SoldyHeadPayload(
        classes: const ['A', 'B'],
        mlpWeight: 0.75,
        threshold: 0.5,
        mean: Float32List(4),
        std: Float32List.fromList([1, 1, 1, 1]),
        mlps: const [],
        trees: const [],
      );
      final emptyPred = emptyBothHead.predictRaw(zeroFeat);
      expect(emptyPred.every((v) => v.isFinite && v == 0.0), isTrue);

      final mlpOnlyMeta = SolderModelMetadata(
        modelName: 'Empty-V6-Guard',
        datasetSource: 'test',
        trainingDate: '2026-12-09',
        classes: const [AppConstants.defectPass, AppConstants.defectD4],
        featureMean: List<double>.filled(80, 0.0),
        featureStd: List<double>.filled(80, 1.0),
        centroids: const [],
        isV6: true,
        mlpWeight: 0.8,
        v6Mean: Float32List(80),
        v6Std: Float32List.fromList(List<double>.filled(80, 1.0)),
        mlps: const [],
        trees: const [],
      );
      final patch = img.Image(width: 32, height: 32);
      final pred = SolderModelEngine(metadata: mlpOnlyMeta).predict(patch, 0.5);
      expect(pred.confidence.isFinite, isTrue);
    });

    testWidgets('12. HistoryScreen swipe-delete error rollback & unmounted ref safety', (tester) async {
      await tester.runAsync(resetDatabaseTables);
      final completers = <Completer<void>>[
        Completer<void>(),
        Completer<void>(),
      ];
      int callIdx = 0;

      final seededId = await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        return await repo.saveInspection(
          InspectionModel(
            inspectionCode: 'SL-HIST-ROLLBACK',
            inspectedAt: DateTime.now().toIso8601String(),
            boardType: AppConstants.boardGeneralPcb,
            totalJoints: 1,
            passCount: 1,
            failCount: 0,
            uncertainCount: 0,
            overallResult: AppConstants.statusPass,
            imagePath: '',
            modelVersion: AppConstants.defaultModelVersion,
            totalInferenceTimeMs: 12,
            imageQualityStatus: 'OPTIMAL',
            manualReviewStatus: false,
            joints: const [
              InspectionJointModel(
                jointIndex: 1,
                bbox: NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1),
                result: AppConstants.statusPass,
                defectTypeId: 1,
                confidence: 0.95,
              ),
            ],
          ),
        );
      });
      expect(seededId, isNotNull);

      final fakeRepo = _ControllableDeleteRepo(
        onDelete: (_) {
          final idx = callIdx < completers.length ? callIdx++ : completers.length - 1;
          return completers[idx].future;
        },
      );

      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HistoryScreen()),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.textContaining('#SL-HIST-ROLLBACK').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('#SL-HIST-ROLLBACK'), findsOneWidget);

      // Swipe to delete -> confirm -> fails -> card rolls back
      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      completers[0].completeError(Exception('disk_io_fail'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to delete record:'), findsOneWidget);
      expect(find.textContaining('#SL-HIST-ROLLBACK'), findsOneWidget);

      // Swipe again, unmount BEFORE async delete resolves -> no disposed ref crash
      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox.shrink());
      completers[1].complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('13. InspectionResultScreen & DetailScreen PDF double-tap concurrency guard & uncertainHeadline', (tester) async {
      await tester.runAsync(resetDatabaseTables);
      final savedId = await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        return await repo.saveInspection(
          InspectionModel(
            inspectionCode: 'SL-PDF-LOCK',
            inspectedAt: DateTime.now().toIso8601String(),
            boardType: AppConstants.boardGeneralPcb,
            totalJoints: 2,
            passCount: 0,
            failCount: 0,
            uncertainCount: 2,
            overallResult: AppConstants.statusUncertain,
            imagePath: '',
            modelVersion: AppConstants.defaultModelVersion,
            totalInferenceTimeMs: 18,
            imageQualityStatus: 'OPTIMAL',
            manualReviewStatus: false,
            joints: const [
              InspectionJointModel(
                jointIndex: 1,
                bbox: NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.1, height: 0.1),
                result: AppConstants.statusUncertain,
                confidence: 0.41,
              ),
              InspectionJointModel(
                jointIndex: 2,
                bbox: NormalizedBoundingBox(x: 0.3, y: 0.3, width: 0.1, height: 0.1),
                result: AppConstants.statusUncertain,
                confidence: 0.43,
              ),
            ],
          ),
        );
      });

      final uncertainResult = MultiSolderInferenceResult(
        isQualityPass: true,
        qualityMessage: 'OPTIMAL',
        totalLatencyMs: 18,
        inspection: InspectionModel(
          inspectionCode: 'SL-UNCERTAIN-02',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 2,
          passCount: 0,
          failCount: 0,
          uncertainCount: 2,
          overallResult: AppConstants.statusUncertain,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 18,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: const [],
        ),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(key: UniqueKey(), home: InspectionResultScreen(result: uncertainResult)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Manual Verification Needed (2 Joints)'), findsOneWidget);

      final resPdfBtn = find.widgetWithIcon(IconButton, Icons.picture_as_pdf_outlined);
      expect(tester.widget<IconButton>(resPdfBtn).onPressed, isNotNull);
      await tester.tap(resPdfBtn);
      await tester.pump();
      expect(tester.widget<IconButton>(resPdfBtn).onPressed, isNull);
      for (int i = 0; i < 40; i++) {
        if (tester.widget<IconButton>(resPdfBtn).onPressed != null &&
            find.textContaining('PDF report created').evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<IconButton>(resPdfBtn).onPressed, isNotNull);
      expect(find.textContaining('PDF report created'), findsOneWidget);

      // DetailScreen PDF button guard
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(key: UniqueKey(), home: InspectionDetailScreen(inspectionId: savedId!)),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.widgetWithIcon(IconButton, Icons.picture_as_pdf_outlined).evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      final detPdfBtn = find.widgetWithIcon(IconButton, Icons.picture_as_pdf_outlined);
      expect(tester.widget<IconButton>(detPdfBtn).onPressed, isNotNull);
      await tester.tap(detPdfBtn);
      await tester.pump();
      expect(tester.widget<IconButton>(detPdfBtn).onPressed, isNull);
      for (int i = 0; i < 40; i++) {
        if (tester.widget<IconButton>(detPdfBtn).onPressed != null &&
            find.textContaining('PDF report created').evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<IconButton>(detPdfBtn).onPressed, isNotNull);
      expect(find.textContaining('PDF report created'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('14. AppStrings EN indonesianSubtitle, AnimatedSparkline i18n, and Android manifest config', (tester) async {
      final enSub = AppStrings.tr('indonesianSubtitle', 'en');
      final idSub = AppStrings.tr('indonesianSubtitle', 'id');
      expect(enSub, isNot(contains('Format resmi')));
      expect(idSub, contains('Format resmi'));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AnimatedSparkline(values: [80.0], locale: 'en'),
                AnimatedSparkline(values: [80.0], locale: 'id'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Need at least 2 days of data for trend'), findsOneWidget);
      expect(find.text('Butuh minimal 2 hari data untuk tren'), findsOneWidget);

      final mainManifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final releaseManifest = File('android/app/src/release/AndroidManifest.xml').readAsStringSync();
      final stylesXml = File('android/app/src/main/res/values/styles.xml').readAsStringSync();

      expect(mainManifest, isNot(contains('android.permission.INTERNET')));
      expect(mainManifest, contains('android.hardware.camera.any'));
      expect(releaseManifest, contains('android.permission.INTERNET'));
      expect(releaseManifest, contains('tools:node="remove"'));
      expect(stylesXml, contains('@color/splash_background'));
    });
  });
}

class _ControllableDeleteRepo extends InspectionRepository {
  final Future<void> Function(int id) onDelete;

  _ControllableDeleteRepo({required this.onDelete}) : super(dbProvider: AppDatabase.instance);

  @override
  Future<void> deleteInspection(int id) => onDelete(id);
}
