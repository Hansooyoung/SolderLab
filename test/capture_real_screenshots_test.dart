import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/localization/locale_provider.dart';
import 'package:solderlab/core/theme/app_theme.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/presentation/screens/inspection_result_screen.dart';
import 'package:solderlab/presentation/screens/joint_review_screen.dart';
import 'package:solderlab/presentation/screens/main_navigation_scaffold.dart';
import 'package:solderlab/presentation/screens/splash_screen.dart';
import 'package:solderlab/presentation/screens/workstation_setup_screen.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_model_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _loadRealFlutterFonts() async {
  final execDir = Directory(p.dirname(Platform.resolvedExecutable));
  final candidates = <String>[
    if (Platform.environment['FLUTTER_ROOT'] != null)
      p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'cache', 'artifacts', 'material_fonts'),
    p.join(execDir.path, '..', '..', 'material_fonts'),
    p.join(execDir.path, '..', '..', '..', 'material_fonts'),
    r'C:\src\flutter\bin\cache\artifacts\material_fonts',
  ];
  final Directory fontsDir = candidates
      .map((c) => Directory(p.normalize(c)))
      .firstWhere(
        (d) => d.existsSync(),
        orElse: () => Directory(candidates.first),
      );
  if (!fontsDir.existsSync()) {
    throw StateError('Flutter material_fonts directory not found at ${fontsDir.path}');
  }

  final robotoLoader = FontLoader('Roboto');
  for (final name in const [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
    'roboto-black.ttf',
    'roboto-italic.ttf',
  ]) {
    final file = File(p.join(fontsDir.path, name));
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      robotoLoader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
  }
  await robotoLoader.load();

  final iconsFile = File(p.join(fontsDir.path, 'materialicons-regular.otf'));
  if (iconsFile.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons');
    final bytes = await iconsFile.readAsBytes();
    iconLoader.addFont(Future.value(ByteData.sublistView(bytes)));
    await iconLoader.load();
  }
}

Future<void> _seedRealisticInspections() async {
  await AppDatabase.instance.close();
  final db = await AppDatabase.instance.database;
  await db.delete('inspection_joints');
  await db.delete('inspections');

  final repo = InspectionRepository(dbProvider: AppDatabase.instance);
  final defectTypes = await repo.getAllDefectTypes();
  final byCode = {for (final d in defectTypes) d.defectCode: d};
  await repo.setSetting('app_locale', 'en');

  final passType = byCode[AppConstants.defectPass]!;
  final d1 = byCode[AppConstants.defectD1]!;
  final d2 = byCode[AppConstants.defectD2]!;
  final d3 = byCode[AppConstants.defectD3]!;
  final d4 = byCode[AppConstants.defectD4]!;
  final d5 = byCode[AppConstants.defectD5]!;

  List<InspectionJointModel> buildJoints(List<(String res, dynamic def)> specs) {
    return [
      for (int i = 0; i < specs.length; i++)
        InspectionJointModel(
          jointIndex: i + 1,
          bbox: NormalizedBoundingBox(
            x: 0.12 + (i % 4) * 0.2,
            y: 0.15 + (i ~/ 4) * 0.2,
            width: 0.1,
            height: 0.1,
          ),
          result: specs[i].$1,
          defectTypeId: specs[i].$2.id as int,
          defectType: specs[i].$2,
          confidence: 0.91,
        ),
    ];
  }

  // Day 1: 7 PASS, 3 FAIL (2 D4, 1 D3) -> 70.0%
  await repo.saveInspection(
    InspectionModel(
      inspectionCode: 'SL-20261129-01',
      inspectedAt: '2026-11-29T09:15:00',
      boardType: AppConstants.boardGeneralPcb,
      totalJoints: 10,
      passCount: 7,
      failCount: 3,
      uncertainCount: 0,
      overallResult: AppConstants.statusFail,
      imagePath: '',
      modelVersion: AppConstants.defaultModelVersion,
      totalInferenceTimeMs: 412,
      imageQualityStatus: 'OPTIMAL',
      manualReviewStatus: false,
      joints: buildJoints([
        for (int i = 0; i < 7; i++) (AppConstants.statusPass, passType),
        (AppConstants.statusFail, d4),
        (AppConstants.statusFail, d4),
        (AppConstants.statusFail, d3),
      ]),
    ),
  );

  // Day 2: 10 PASS, 2 FAIL (1 D2, 1 D1) -> 83.3%
  await repo.saveInspection(
    InspectionModel(
      inspectionCode: 'SL-20261130-01',
      inspectedAt: '2026-11-30T14:20:00',
      boardType: AppConstants.boardSmdMixed,
      totalJoints: 12,
      passCount: 10,
      failCount: 2,
      uncertainCount: 0,
      overallResult: AppConstants.statusFail,
      imagePath: '',
      modelVersion: AppConstants.defaultModelVersion,
      totalInferenceTimeMs: 385,
      imageQualityStatus: 'OPTIMAL',
      manualReviewStatus: false,
      joints: buildJoints([
        for (int i = 0; i < 10; i++) (AppConstants.statusPass, passType),
        (AppConstants.statusFail, d2),
        (AppConstants.statusFail, d1),
      ]),
    ),
  );

  // Day 3: 13 PASS, 1 FAIL (1 D5) -> 92.9%
  await repo.saveInspection(
    InspectionModel(
      inspectionCode: 'SL-20261201-01',
      inspectedAt: '2026-12-01T10:05:00',
      boardType: AppConstants.boardHeaderConnector,
      totalJoints: 14,
      passCount: 13,
      failCount: 1,
      uncertainCount: 0,
      overallResult: AppConstants.statusFail,
      imagePath: '',
      modelVersion: AppConstants.defaultModelVersion,
      totalInferenceTimeMs: 348,
      imageQualityStatus: 'OPTIMAL',
      manualReviewStatus: false,
      joints: buildJoints([
        for (int i = 0; i < 13; i++) (AppConstants.statusPass, passType),
        (AppConstants.statusFail, d5),
      ]),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempPreviewDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempPreviewDir = Directory.systemTemp.createTempSync('solderlab_ss_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall methodCall) async {
      return tempPreviewDir.path;
    });
    await _loadRealFlutterFonts();
  });

  tearDownAll(() async {
    PaintingBinding.instance.imageCache.clear();
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      if (tempPreviewDir.existsSync()) {
        tempPreviewDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('SOLDERLAB REAL ENGINE SCREENSHOT RENDERING (ENGLISH)', () {
    final writeRepoPreviews = Platform.environment['SOLDERLAB_UPDATE_PREVIEWS'] == '1';
    late Directory outputDir;

    setUpAll(() {
      outputDir = writeRepoPreviews
          ? Directory('docs/preview/real_app_screenshots')
          : Directory('${tempPreviewDir.path}/rendered_previews');
      if (!outputDir.existsSync()) {
        outputDir.createSync(recursive: true);
      }
    });

    Future<void> captureWidget({
      required WidgetTester tester,
      required Widget widget,
      required String filename,
      Size size = const Size(390, 844),
      double pixelRatio = 2.0,
    }) async {
      final key = GlobalKey();
      final container = ProviderContainer();
      container.read(localeProvider.notifier).setLocale('en');

      tester.view.physicalSize = Size(size.width * pixelRatio, size.height * pixelRatio);
      tester.view.devicePixelRatio = pixelRatio;

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.solderLabTheme,
              home: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: widget,
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        });
        await tester.pump();

        for (int i = 0; i < 30; i++) {
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 1400));
        expect(tester.takeException(), isNull);

        final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        ui.Image? image;
        Uint8List? pngBytes;

        await tester.runAsync(() async {
          image = await boundary.toImage(pixelRatio: pixelRatio);
          final byteData = await image!.toByteData(format: ui.ImageByteFormat.png);
          pngBytes = byteData!.buffer.asUint8List();
        });

        final file = File('${outputDir.path}/$filename');
        file.writeAsBytesSync(pngBytes!);
        // ignore: avoid_print
        print('Saved Real Screenshot: ${file.path} (${image!.width}x${image!.height} px)');
      } finally {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.pump(const Duration(seconds: 1));

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    }

    testWidgets('1. Capture Splash Screen Real', (WidgetTester tester) async {
      await captureWidget(
        tester: tester,
        widget: const SplashScreen(autoStart: false),
        filename: '01_splash_screen.png',
      );
    });

    testWidgets('2. Capture Dashboard Home Screen Real (Seeded Multi-Day)', (WidgetTester tester) async {
      await tester.runAsync(_seedRealisticInspections);
      await captureWidget(
        tester: tester,
        widget: const MainNavigationScaffold(initialIndex: 0),
        filename: '02_dashboard_home.png',
      );
    });

    testWidgets('3. Capture Workstation Setup Checklist Screen Real', (WidgetTester tester) async {
      await captureWidget(
        tester: tester,
        widget: const WorkstationSetupScreen(),
        filename: '03_workstation_setup.png',
      );
    });

    testWidgets('4. Capture Joint Review & Calibration Screen Real (Real PCB Fixture)', (WidgetTester tester) async {
      late CapturePrecheckResult precheck;
      await tester.runAsync(() async {
        final meta = await SolderModelMetadata.load();
        final fixtureBytes = await File('test/fixtures/clean_tht_board_defect.jpg').readAsBytes();
        precheck = await AIInferenceService.precheckAndDetectCapture(
          rawBytes: fixtureBytes,
          stagingDirPath: p.join(tempPreviewDir.path, 'qc_staging'),
          metadata: meta,
          locale: 'en',
        );
      });

      expect(precheck.isQualityPass, isTrue);
      expect(precheck.optimizedImagePath, isNotNull);
      expect(precheck.detectedBoxes, isNotEmpty);

      final imgFile = File(precheck.optimizedImagePath!);
      await captureWidget(
        tester: tester,
        widget: JointReviewScreen(
          imagePath: imgFile.path,
          initialBoxes: precheck.detectedBoxes,
          boardType: AppConstants.boardGeneralPcb,
        ),
        filename: '04_joint_review_calibration.png',
      );
    });

    testWidgets('5. Capture Inspection Result Screen Real (Soldy-Net-V7 on Defect PCB)', (WidgetTester tester) async {
      late MultiSolderInferenceResult inferenceResult;
      await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        final defectTypes = await repo.getAllDefectTypes();
        final meta = await SolderModelMetadata.load();
        final rawBytes = await File('test/fixtures/clean_tht_board_defect.jpg').readAsBytes();
        final precheck = await AIInferenceService.precheckAndDetectCapture(
          rawBytes: rawBytes,
          stagingDirPath: p.join(tempPreviewDir.path, 'qc_staging'),
          metadata: meta,
          locale: 'en',
        );
        final optBytes = precheck.optimizedImagePath != null
            ? await File(precheck.optimizedImagePath!).readAsBytes()
            : rawBytes;
        final aiService = AIInferenceService(
          defectTypes: defectTypes,
          modelEngine: SolderModelEngine(metadata: meta),
        );
        inferenceResult = await aiService.processMultiJointInspection(
          rawImageBytes: optBytes,
          jointBoxes: precheck.detectedBoxes,
          boardType: AppConstants.boardGeneralPcb,
          locale: 'en',
        );
      });

      expect(inferenceResult.isQualityPass, isTrue);
      expect(inferenceResult.inspection, isNotNull);
      final insp = inferenceResult.inspection!;
      expect(insp.totalJoints, equals(insp.joints.length));

      final annotatedFile = File(insp.imagePath);
      expect(annotatedFile.existsSync(), isTrue);

      await captureWidget(
        tester: tester,
        widget: InspectionResultScreen(result: inferenceResult),
        filename: '05_inspection_result_reject.png',
      );
    });

    testWidgets('6. Capture IPC Standard Guide Screen Real (incl. D5 Pinhole)', (WidgetTester tester) async {
      await captureWidget(
        tester: tester,
        widget: const MainNavigationScaffold(initialIndex: 1),
        filename: '06_ipc_standard_screen.png',
      );
    });

    testWidgets('7. Capture Statistics & Pareto Analytics Screen Real', (WidgetTester tester) async {
      await tester.runAsync(_seedRealisticInspections);
      await captureWidget(
        tester: tester,
        widget: const MainNavigationScaffold(initialIndex: 2),
        filename: '07_statistics_analytics.png',
      );
    });
  });
}
