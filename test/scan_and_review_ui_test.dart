import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/localization/locale_provider.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/defect_type_model.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/presentation/screens/inspection_result_screen.dart';
import 'package:solderlab/presentation/screens/joint_review_screen.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempRootDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempRootDir = Directory.systemTemp.createTempSync('solderlab_ui_suite_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall methodCall) async {
      return tempRootDir.path;
    });
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      if (tempRootDir.existsSync()) {
        tempRootDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('SOLDERLAB SCAN & REVIEW UI TESTS (EN DEFAULT + ID SWITCH)', () {
    late String testImagePath;

    setUp(() async {
      final tempDir = Directory('${tempRootDir.path}/ui_case_${DateTime.now().microsecondsSinceEpoch}');
      tempDir.createSync(recursive: true);
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final image = img.Image(width: 400, height: 400);
      img.fill(image, color: img.ColorRgb8(120, 120, 120));
      img.fillCircle(image, x: 200, y: 200, radius: 30, color: img.ColorRgb8(240, 240, 240));

      final file = File('${tempDir.path}/test_board.png');
      await file.writeAsBytes(img.encodePng(image));
      testImagePath = file.path;
    });

    testWidgets('1. JointReviewScreen: Render photo, add/remove reticle pads in EN & ID', (WidgetTester tester) async {
      final initialBoxes = [
        const NormalizedBoundingBox(x: 0.5, y: 0.5, width: 0.15, height: 0.15),
      ];
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: JointReviewScreen(
              imagePath: testImagePath,
              initialBoxes: initialBoxes,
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

      expect(find.text('Confirm Solder Points (1 Pad)'), findsOneWidget);
      expect(find.text('1 PAD'), findsOneWidget);
      expect(find.text('Start Quality Evaluation (1 Point) →'), findsOneWidget);

      // Tap inside the fitted 400x400 PCB photo region (away from the (0.5, 0.5) pad)
      final addTapPos = tester.getCenter(find.byType(Image)) - const Offset(80, 80);
      await tester.tapAt(addTapPos);
      await tester.pumpAndSettle();

      expect(find.text('Confirm Solder Points (2 Pads)'), findsOneWidget);
      expect(find.text('2 PADS'), findsOneWidget);

      await tester.tapAt(addTapPos);
      await tester.pumpAndSettle();

      expect(find.text('Confirm Solder Points (1 Pad)'), findsOneWidget);
      expect(find.text('1 PAD'), findsOneWidget);

      // Verify instant Bahasa Indonesia toggle, then guarantee English restore on teardown
      addTearDown(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('app_locale', 'en');
      });
      container.read(localeProvider.notifier).setLocale('id');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi Titik Solder (1 Pad)'), findsOneWidget);
      expect(find.text('Mulai Evaluasi Mutu (1 Titik) →'), findsOneWidget);

      container.read(localeProvider.notifier).setLocale('en');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
    });

    testWidgets('2. InspectionResultScreen: Metrics, IPC Override, Persistence & Bilingual Parity', (WidgetTester tester) async {
      await tester.runAsync(() async {
        await AppDatabase.instance.close();
        final db = await AppDatabase.instance.database;
        await db.delete('inspection_joints');
        await db.delete('inspections');
      });

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now().toIso8601String();
      // Match real inference shape: inspection id & joint row ids are null prior to Save to Log
      final mockInspection = InspectionModel(
        inspectionCode: 'SL-20261201-TEST99',
        inspectedAt: now,
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: 2,
        passCount: 1,
        failCount: 1,
        uncertainCount: 0,
        overallResult: 'FAIL',
        imagePath: testImagePath,
        modelVersion: 'Soldy-Net-V7',
        totalInferenceTimeMs: 1240,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: [
          InspectionJointModel(
            jointIndex: 1,
            bbox: const NormalizedBoundingBox(x: 0.2, y: 0.3, width: 0.1, height: 0.1),
            result: 'FAIL',
            confidence: 0.88,
            defectTypeId: 5,
            defectType: const DefectTypeModel(
              id: 5,
              defectCode: 'D4_EXCESS',
              defectName: 'Excess Solder',
              description: 'Excessive bulbous tin',
              category: 'VOLUME',
              qualityStatus: 'FAIL',
            ),
          ),
          InspectionJointModel(
            jointIndex: 2,
            bbox: const NormalizedBoundingBox(x: 0.4, y: 0.3, width: 0.1, height: 0.1),
            result: 'PASS',
            defectTypeId: 1,
            confidence: 0.95,
          ),
        ],
      );

      final inferenceResult = MultiSolderInferenceResult(
        isQualityPass: true,
        qualityMessage: 'OPTIMAL',
        inspection: mockInspection,
        annotatedImagePath: testImagePath,
        totalLatencyMs: 1240,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: InspectionResultScreen(result: inferenceResult),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Default English checks
      expect(find.text('Solder Inspection Results'), findsOneWidget);
      expect(find.text('REWORK'), findsWidgets);
      expect(find.text('#SL-20261201-TEST99 • General PCB (THT)'), findsOneWidget);
      expect(find.text('1 Solder Joint(s) Require Rework'), findsOneWidget);

      expect(find.text('TOTAL JOINTS'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsWidgets);

      expect(find.text('JOINTS REQUIRING REWORK'), findsOneWidget);
      expect(find.text('Joint #1 • Solder Pad'), findsOneWidget);
      expect(find.text('Excess Solder'), findsOneWidget);
      expect(find.text('Action: Touch heated tip with fluxed copper wick to draw away excess solder.'), findsOneWidget);

      // Manual override Joint #1 -> PASS_NORMAL
      await tester.ensureVisible(find.text('Joint #1 • Solder Pad'));
      await tester.tap(find.text('Joint #1 • Solder Pad'));
      await tester.pumpAndSettle();
      expect(find.text('Manual Override • Joint #1'), findsOneWidget);
      await tester.tap(find.text('PASS_NORMAL'));
      await tester.pumpAndSettle();

      expect(find.text('Standard Passed: Optimal Solder'), findsOneWidget);

      // Save button
      expect(find.text('Save to Log'), findsOneWidget);
      await tester.tap(find.text('Save to Log'));
      await tester.pump();

      for (int i = 0; i < 30; i++) {
        if (find.text('Saved').evaluate().isNotEmpty) break;
        await tester.runAsync(() async {
          await Future.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
      }

      expect(find.text('Saved'), findsOneWidget);

      late List<InspectionModel> persistedRows;
      await tester.runAsync(() async {
        persistedRows = await InspectionRepository(dbProvider: AppDatabase.instance)
            .getInspections(searchQuery: 'SL-20261201-TEST99');
      });
      expect(persistedRows.length, equals(1));
      expect(persistedRows.first.overallResult, equals('PASS'));
      expect(persistedRows.first.joints.length, equals(2));

      // Switch to Bahasa Indonesia and verify live UI translation
      addTearDown(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('app_locale', 'en');
      });
      container.read(localeProvider.notifier).setLocale('id');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.text('Hasil Pemeriksaan Solder'), findsOneWidget);
      expect(find.text('Tersimpan'), findsOneWidget);

      container.read(localeProvider.notifier).setLocale('en');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
    });
  });
}
