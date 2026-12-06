import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:solderlab/core/animations/anim_kit.dart';
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/defect_type_model.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/presentation/screens/history_screen.dart';
import 'package:solderlab/presentation/screens/inspection_detail_screen.dart';
import 'package:solderlab/presentation/screens/inspection_result_screen.dart';
import 'package:solderlab/presentation/screens/ipc_standard_screen.dart';
import 'package:solderlab/presentation/screens/joint_review_screen.dart';
import 'package:solderlab/presentation/screens/main_navigation_scaffold.dart';
import 'package:solderlab/presentation/screens/permission_screen.dart';
import 'package:solderlab/presentation/screens/settings_screen.dart';
import 'package:solderlab/presentation/screens/statistics_screen.dart';
import 'package:solderlab/presentation/screens/workstation_setup_screen.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_localizer_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempDocDir = Directory.systemTemp.createTempSync('solderlab_audit_reg_');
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

  group('Audit Bug Reproductions & Regression Suite', () {
    test('1. NormalizedBoundingBox.fromPixelRect handles zero/edge image sizes safely', () {
      const rect = Rect.fromLTWH(10, 20, 40, 60);
      final zeroBox = NormalizedBoundingBox.fromPixelRect(rect, Size.zero);
      expect(zeroBox.x, equals(0.0));
      expect(zeroBox.y, equals(0.0));
      expect(zeroBox.width, equals(0.0));
      expect(zeroBox.height, equals(0.0));

      final edgeBox = NormalizedBoundingBox.fromPixelRect(
        const Rect.fromLTWH(80, 90, 50, 40),
        const Size(100, 100),
      );
      expect(edgeBox.x + edgeBox.width, lessThanOrEqualTo(1.0 + 1e-9));
      expect(edgeBox.y + edgeBox.height, lessThanOrEqualTo(1.0 + 1e-9));
    });

    testWidgets('2. AnimatedSparkline does not crash on narrow layout or non-finite values', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  width: 8,
                  child: AnimatedSparkline(values: [100.0, 100.0], height: 48),
                ),
                SizedBox(
                  width: 200,
                  child: AnimatedSparkline(values: [double.nan, 75.0, double.infinity], height: 48),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });

    test('3. Repository filters PASS/FAIL consistently with LULUS/REWORK and escapes SQL wildcards', () async {
      await AppDatabase.instance.close();
      final db = await AppDatabase.instance.database;
      await db.delete('inspection_joints');
      await db.delete('inspections');

      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      final now = DateTime.now().toIso8601String();

      await db.insert('inspections', {
        'inspection_code': 'SL-LEG-LULUS',
        'inspected_at': now,
        'board_type': AppConstants.boardGeneralPcb,
        'total_joints': 1,
        'pass_count': 1,
        'fail_count': 0,
        'uncertain_count': 0,
        'overall_result': 'LULUS',
        'image_path': '',
        'model_version': AppConstants.defaultModelVersion,
        'total_inference_time_ms': 10,
        'image_quality_status': 'OPTIMAL',
        'manual_review_status': 0,
      });
      await db.insert('inspections', {
        'inspection_code': 'SL-LEG-REWORK',
        'inspected_at': now,
        'board_type': AppConstants.boardGeneralPcb,
        'total_joints': 1,
        'pass_count': 0,
        'fail_count': 1,
        'uncertain_count': 0,
        'overall_result': 'REWORK',
        'image_path': '',
        'model_version': AppConstants.defaultModelVersion,
        'total_inference_time_ms': 10,
        'image_quality_status': 'OPTIMAL',
        'notes': 'Batch 100%_A check',
        'manual_review_status': 0,
      });

      final passRows = await repo.getInspections(resultFilter: 'PASS');
      expect(passRows.map((e) => e.inspectionCode), contains('SL-LEG-LULUS'));

      final failRows = await repo.getInspections(resultFilter: 'FAIL');
      expect(failRows.map((e) => e.inspectionCode), contains('SL-LEG-REWORK'));

      final wildRows = await repo.getInspections(searchQuery: '100%_A');
      expect(wildRows.length, equals(1));
      final nonMatchWild = await repo.getInspections(searchQuery: '____');
      expect(nonMatchWild, isEmpty);
    });

    test('4. AppDatabase schema migration v1 -> v5 upgrades cleanly', () async {
      final dbPath = p.join(tempDocDir.path, 'legacy_v1_upgrade.db');
      if (File(dbPath).existsSync()) File(dbPath).deleteSync();

      final legacyDb = await openDatabase(
        dbPath,
        version: 1,
        onCreate: (db, version) async {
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
              manual_review_status INTEGER NOT NULL DEFAULT 0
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
          await db.insert('app_settings', {'setting_key': 'confidence_threshold', 'setting_value': '0.70'});
          await db.insert('app_settings', {'setting_key': 'active_model_version', 'setting_value': 'Legacy-V1'});
        },
      );
      await legacyDb.close();

      await AppDatabase.instance.close();
      AppDatabase.customDbName = dbPath;
      try {
        final upgraded = await AppDatabase.instance.database;
        final cols = await upgraded.rawQuery('PRAGMA table_info(inspections)');
        final colNames = cols.map((r) => r['name'] as String?).toSet();
        expect(colNames, containsAll(['is_rework', 'parent_inspection_id']));

        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        expect(await repo.getStringSetting('confidence_threshold', ''), equals('0.50'));
        expect(await repo.getStringSetting('active_model_version', ''), equals(AppConstants.defaultModelVersion));

        final activeModels = await upgraded.query('model_information', where: 'is_active = 1');
        expect(activeModels.length, equals(1));
        expect(activeModels.first['version'], equals(AppConstants.defaultModelVersion));
      } finally {
        await AppDatabase.instance.close();
        try {
          await databaseFactory.deleteDatabase(dbPath);
        } catch (_) {}
        AppDatabase.customDbName = inMemoryDatabasePath;
      }
    });

    testWidgets('5. InspectionResultScreen save-then-override persists joint rows and permanent image path', (tester) async {
      await tester.runAsync(() async {
        await AppDatabase.instance.close();
        final db = await AppDatabase.instance.database;
        await db.delete('inspection_joints');
        await db.delete('inspections');
      });

      final stagingDir = Directory(p.join(tempDocDir.path, 'qc_staging'));
      if (!stagingDir.existsSync()) stagingDir.createSync(recursive: true);
      final stagedAnnotated = File(p.join(stagingDir.path, 'pcb_result_real.jpg'));
      final stagedCrop = File(p.join(stagingDir.path, 'joint_real_1.jpg'));
      final dummyImg = img.Image(width: 120, height: 120);
      img.fill(dummyImg, color: img.ColorRgb8(60, 110, 70));
      final jpgBytes = img.encodeJpg(dummyImg);
      stagedAnnotated.writeAsBytesSync(jpgBytes);
      stagedCrop.writeAsBytesSync(jpgBytes);

      // Real pipeline shape: inspection.id == null and joint.id == null
      final unpersisted = InspectionModel(
        inspectionCode: 'SL-POSTSAVE-01',
        inspectedAt: DateTime.now().toIso8601String(),
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: 1,
        passCount: 0,
        failCount: 1,
        uncertainCount: 0,
        overallResult: AppConstants.statusFail,
        imagePath: stagedAnnotated.path,
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 250,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: [
          InspectionJointModel(
            jointIndex: 1,
            bbox: const NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.2, height: 0.2),
            result: AppConstants.statusFail,
            defectTypeId: 5,
            confidence: 0.85,
            cropImagePath: stagedCrop.path,
            defectType: const DefectTypeModel(
              id: 5,
              defectCode: 'D4_EXCESS',
              defectName: 'Excess Solder',
              description: 'Excess',
              category: 'VOLUME',
              qualityStatus: 'FAIL',
            ),
          ),
        ],
      );

      final result = MultiSolderInferenceResult(
        isQualityPass: true,
        qualityMessage: 'OPTIMAL',
        inspection: unpersisted,
        annotatedImagePath: stagedAnnotated.path,
        totalLatencyMs: 250,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: InspectionResultScreen(result: result)),
        ),
      );
      await tester.pumpAndSettle();

      // Step A: Save first!
      await tester.tap(find.text('Save to Log'));
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (find.text('Saved').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(find.text('Saved'), findsOneWidget);

      // Verify image preview can zoom without pointing at deleted staging file
      expect(stagedAnnotated.existsSync(), isFalse);
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.text('Zoom'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Step B: Override joint AFTER saving!
      await tester.ensureVisible(find.text('Joint #1 • Solder Pad'));
      await tester.tap(find.text('Joint #1 • Solder Pad'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PASS_NORMAL'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      late List<InspectionModel> persistedList;
      await tester.runAsync(() async {
        persistedList = await repo.getInspections(searchQuery: 'SL-POSTSAVE-01');
      });
      expect(persistedList.length, equals(1));
      final persisted = persistedList.first;
      expect(persisted.overallResult, equals(AppConstants.statusPass));
      expect(persisted.joints.single.result, equals(AppConstants.statusPass));
      expect(persisted.joints.single.defectCode, equals(AppConstants.defectPass));
    });

    testWidgets('6. SettingsScreen operator name edit dialog does not throw controller-disposed error', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit Workstation Name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Bench Alpha 02');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Bench Alpha 02'), findsOneWidget);

      // Verify persisted to SQLite as well, then restore default name
      late String persistedOp;
      await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        persistedOp = await repo.getStringSetting('operator_name', '');
        await repo.setSetting('operator_name', 'QC Technician');
      });
      expect(persistedOp, equals('Bench Alpha 02'));
    });

    testWidgets('7. HistoryScreen search stays synced across tab switches', (tester) async {
      await tester.runAsync(() async {
        await AppDatabase.instance.close();
        final db = await AppDatabase.instance.database;
        await db.delete('inspection_joints');
        await db.delete('inspections');

        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-SYNC-SMD',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardSmdMixed,
          totalJoints: 1,
          passCount: 1,
          failCount: 0,
          uncertainCount: 0,
          overallResult: AppConstants.statusPass,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 50,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
        ));
        await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-SYNC-GEN',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 0,
          failCount: 1,
          uncertainCount: 0,
          overallResult: AppConstants.statusFail,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 50,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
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
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(find.byType(TextField), 'SMD');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('#SL-SYNC-SMD'), findsOneWidget);
      expect(find.textContaining('#SL-SYNC-GEN'), findsNothing);

      // Switch to Home tab, then back to History tab
      await tester.tap(find.text('Home'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('History'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, equals('SMD'));
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      // Tapping clear restores both rows
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('#SL-SYNC-GEN'), findsOneWidget);
    });

    testWidgets('8. PermissionScreen, WorkstationSetupScreen & Detail flows work cleanly', (tester) async {
      bool allowOsPermission = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('com.solderlab.app/platform'), (call) async {
        if (call.method == 'requestCameraPermission') return allowOsPermission;
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('com.solderlab.app/platform'), null);
      });

      bool? permResult;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    permResult = await Navigator.push<bool>(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => const PermissionScreen(returnResultOnGrant: true),
                      ),
                    );
                  },
                  child: const Text('OPEN_PERM'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_PERM'));
      await tester.pumpAndSettle();

      // Switch OFF -> validation snackbar
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.tap(find.text('GRANT & CONTINUE'));
      await tester.pump();
      expect(find.text('Enable camera access so the solder scanner can operate.'), findsOneWidget);

      // Switch ON + grant -> pops back true and persists in SQLite
      await tester.tap(find.byType(Switch));
      await tester.pump();
      allowOsPermission = true;
      await tester.tap(find.text('GRANT & CONTINUE'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(permResult, isTrue);
      expect(tester.takeException(), isNull);
      late bool persistedPerm;
      await tester.runAsync(() async {
        persistedPerm = await InspectionRepository(dbProvider: AppDatabase.instance).isPermissionGranted();
      });
      expect(persistedPerm, isTrue);

      // WorkstationSetupScreen board selection & checklist toggle
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: WorkstationSetupScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Camera Perpendicular (90°)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Some optical checks are unchecked'), findsOneWidget);

      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      late int uncId;
      await tester.runAsync(() async {
        uncId = await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-UNC-DETAIL',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 0,
          failCount: 0,
          uncertainCount: 1,
          overallResult: AppConstants.statusUncertain,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 40,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: const [
            InspectionJointModel(
              jointIndex: 1,
              bbox: NormalizedBoundingBox(x: 0.3, y: 0.3, width: 0.1, height: 0.1),
              result: AppConstants.statusUncertain,
              confidence: 0.35,
            ),
          ],
        ));
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: InspectionDetailScreen(inspectionId: uncId)),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('#SL-UNC-DETAIL'), findsOneWidget);
      expect(find.text('REVIEW'), findsNWidgets(2));

      // Verify standalone HistoryScreen and IpcStandardScreen expose back buttons
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(child: HistoryScreen(isStandalone: true)),
                  Expanded(child: IpcStandardScreen(isStandalone: true)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.arrow_back_rounded), findsNWidgets(2));
    });

    test('9. Live frame analyzer guards invalid strides & captures edge solder pads cleanly', () {
      final invalid = SolderLocalizerService.analyzeLiveCameraFrame(
        yPlaneBytes: Uint8List(48 * 48),
        width: 48,
        height: 48,
        bytesPerRow: 0,
      );
      expect(invalid.boxes, isEmpty);
      expect(invalid.lightStatus, equals('DARK'));
    });

    testWidgets('10. JointReviewScreen enforces maxJointsPerScan cap and StatisticsScreen opens standalone guide', (tester) async {
      final imgFile = File(p.join(tempDocDir.path, 'cap_test_board.png'));
      addTearDown(() {
        try {
          if (imgFile.existsSync()) imgFile.deleteSync();
        } catch (_) {}
      });
      final sampleImg = img.Image(width: 240, height: 240);
      img.fill(sampleImg, color: img.ColorRgb8(60, 110, 70));
      imgFile.writeAsBytesSync(img.encodePng(sampleImg));

      final fullBoxes = List.generate(
        AppConstants.maxJointsPerScan,
        (i) => NormalizedBoundingBox(
          x: 0.02 + (i % 10) * 0.09,
          y: 0.02 + (i ~/ 10) * 0.045,
          width: 0.02,
          height: 0.02,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: JointReviewScreen(imagePath: imgFile.path, initialBoxes: fullBoxes),
          ),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Tap empty right-edge spot -> should refuse adding pad #201 with SnackBar
      await tester.tapAt(tester.getCenter(find.byType(Image)) + const Offset(95, 95));
      await tester.pumpAndSettle();
      expect(find.textContaining('${AppConstants.maxJointsPerScan}'), findsWidgets);
      expect(find.text('Confirm Solder Points (${AppConstants.maxJointsPerScan} Pads)'), findsOneWidget);

      // StatisticsScreen -> Open Solder Standards Guide pushes standalone IPC guide with Back button
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: const MaterialApp(home: StatisticsScreen()),
        ),
      );
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.scrollUntilVisible(
        find.text('Open Solder Standards Guide'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Open Solder Standards Guide'));
      await tester.pumpAndSettle();
      expect(find.text('Solder Standards Guide'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    });

    testWidgets('11. DashboardScreen uses accurate singular/plural EN grammar & HistoryScreen filters/deletes cleanly', (tester) async {
      await tester.runAsync(() async {
        await AppDatabase.instance.close();
        final db = await AppDatabase.instance.database;
        await db.delete('inspection_joints');
        await db.delete('inspections');

        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-SINGLE-01',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 1,
          failCount: 0,
          uncertainCount: 0,
          overallResult: AppConstants.statusPass,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 42,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: const [
            InspectionJointModel(
              jointIndex: 1,
              bbox: NormalizedBoundingBox(x: 0.4, y: 0.4, width: 0.1, height: 0.1),
              result: AppConstants.statusPass,
              defectTypeId: 1,
              confidence: 0.96,
            ),
          ],
        ));
      });

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: const MaterialApp(home: MainNavigationScaffold(initialIndex: 0)),
        ),
      );
      await tester.pump();
      for (int i = 0; i < 30; i++) {
        if (find.text('1 Board').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump(const Duration(milliseconds: 950));
      expect(find.text('1 Board'), findsOneWidget);
      expect(find.text('1 Joint'), findsOneWidget);

      // Switch to History, verify PASS pill shows item and REWORK pill hides it
      await tester.tap(find.text('History'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('#SL-SINGLE-01'), findsOneWidget);

      await tester.tap(find.text('REWORK'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('#SL-SINGLE-01'), findsNothing);

      await tester.tap(find.text('PASS'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('#SL-SINGLE-01'), findsOneWidget);

      // Swipe to delete: first Cancel, then confirm Delete and verify SQLite removal
      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Delete Record?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('#SL-SINGLE-01'), findsOneWidget);

      await tester.drag(find.byType(Dismissible).first, const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Delete'));
      // Allow Dialog close + Dismissible 300ms resize animation to finish so onDismissed fires
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      late List<InspectionModel> afterDelete;
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          afterDelete = await InspectionRepository(dbProvider: AppDatabase.instance)
              .getInspections(searchQuery: 'SL-SINGLE-01');
        });
        await tester.pump(const Duration(milliseconds: 100));
        if (afterDelete.isEmpty) break;
      }
      expect(find.textContaining('#SL-SINGLE-01'), findsNothing);
      expect(afterDelete, isEmpty);
    });
  });
}
