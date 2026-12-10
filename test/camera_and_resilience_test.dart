import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:solderlab/core/animations/anim_kit.dart';
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/localization/app_strings.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/defect_type_model.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/features/shared/widgets/soldy_avatar_animated.dart';
import 'package:solderlab/features/shared/widgets/soldy_coach_banner.dart';
import 'package:solderlab/presentation/providers/inspection_providers.dart';
import 'package:solderlab/presentation/screens/camera_scan_screen.dart';
import 'package:solderlab/presentation/screens/history_screen.dart';
import 'package:solderlab/presentation/screens/inspection_result_screen.dart';
import 'package:solderlab/presentation/screens/joint_review_screen.dart';
import 'package:solderlab/presentation/screens/settings_screen.dart';
import 'package:solderlab/presentation/widgets/app_logo.dart';
import 'package:solderlab/presentation/widgets/bounding_box_overlay.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_localizer_service.dart';
import 'package:solderlab/services/ai/solder_model_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeCameraController extends CameraController {
  final Future<XFile> Function() onTakePicture;
  final bool throwOnFlash;
  final VoidCallback onInitCalled;
  final VoidCallback onDisposeCalled;

  bool disposed = false;

  _FakeCameraController(
    super.description,
    super.preset, {
    super.enableAudio,
    super.imageFormatGroup,
    required this.onTakePicture,
    required this.onInitCalled,
    required this.onDisposeCalled,
    this.throwOnFlash = false,
  });

  @override
  Future<void> initialize() async {
    onInitCalled();
    value = value.copyWith(
      isInitialized: true,
      previewSize: const Size(1280, 720),
      flashMode: FlashMode.off,
      focusMode: FocusMode.auto,
    );
  }

  @override
  Widget buildPreview() => const ColoredBox(color: Color(0xFF1E293B));

  @override
  Future<void> setFocusMode(FocusMode mode) async {
    value = value.copyWith(focusMode: mode);
  }

  @override
  Future<double> getMaxZoomLevel() async => 2.0;

  @override
  Future<void> setZoomLevel(double zoom) async {}

  @override
  Future<void> setFlashMode(FlashMode mode) async {
    if (throwOnFlash) {
      throw CameraException('flashError', 'Simulated flash failure');
    }
    value = value.copyWith(flashMode: mode);
  }

  @override
  Future<void> startImageStream(onLatestImageAvailable onAvailable) async {
    value = value.copyWith(isStreamingImages: true);
  }

  @override
  Future<void> stopImageStream() async {
    value = value.copyWith(isStreamingImages: false);
  }

  @override
  Future<XFile> takePicture() => onTakePicture();

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    onDisposeCalled();
    value = value.copyWith(isInitialized: false, isStreamingImages: false);
    await super.dispose();
  }
}

class _SlowOrFailingSettingsRepo extends InspectionRepository {
  final bool failSetSetting;
  final Completer<int>? saveCompleter;

  _SlowOrFailingSettingsRepo({
    this.failSetSetting = false,
    this.saveCompleter,
  }) : super(dbProvider: AppDatabase.instance);

  @override
  Future<void> setSetting(String key, String value) async {
    if (failSetSetting) {
      throw Exception('settings_write_failed');
    }
    return super.setSetting(key, value);
  }

  @override
  Future<int> saveInspection(InspectionModel inspection) async {
    if (saveCompleter != null) {
      return await saveCompleter!.future;
    }
    return super.saveInspection(inspection);
  }

  @override
  Future<InspectionModel?> getInspectionById(int id) async {
    if (saveCompleter != null) return null;
    return super.getInspectionById(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempDocDir = Directory.systemTemp.createTempSync('solderlab_cam_resilience_');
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

  group('CameraScanScreen & Resilience Regressions', () {
    testWidgets('1. CameraScanScreen handles empty cameras and flash error rollback', (tester) async {
      await tester.runAsync(() async {
        final repo = InspectionRepository(dbProvider: AppDatabase.instance);
        await repo.setPermissionGranted(true);
        await repo.setSetting('blur_threshold', AppConstants.defaultBlurThreshold.toString());
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // A. No cameras found -> displays localized Camera Not Found dialog
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: CameraScanScreen(
              availableCamerasLoader: () async => const <CameraDescription>[],
            ),
          ),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.text('Camera Not Found').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Camera Not Found'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pump(const Duration(milliseconds: 300));

      // B. Flash exception does NOT desync flash toggle state
      int initCount = 0;
      int disposeCount = 0;
      const fakeDesc = CameraDescription(
        name: 'back_0',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            key: UniqueKey(),
            home: CameraScanScreen(
              availableCamerasLoader: () async => const [fakeDesc],
              cameraControllerBuilder: (d, preset, {enableAudio = false, imageFormatGroup}) => _FakeCameraController(
                d,
                preset,
                enableAudio: enableAudio,
                imageFormatGroup: imageFormatGroup,
                throwOnFlash: true,
                onInitCalled: () => initCount++,
                onDisposeCalled: () => disposeCount++,
                onTakePicture: () async => XFile(p.join(tempDocDir.path, 'unused.jpg')),
              ),
            ),
          ),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (initCount > 0 && find.byIcon(Icons.flash_off).evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(initCount, equals(1));
      await tester.tap(find.byIcon(Icons.flash_off));
      await tester.pumpAndSettle();
      // Flash must remain OFF because setFlashMode threw
      expect(find.byIcon(Icons.flash_off), findsOneWidget);
      expect(find.byIcon(Icons.flash_on), findsNothing);

      // Toggle Macro mode & Zoom clamp
      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pump();
      expect(find.text('Macro Joint Inspection'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.text('1.5x'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.text('2.0x'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(disposeCount, greaterThanOrEqualTo(1));
    });

    testWidgets('2. CameraScanScreen awaits dark quality warning & avoids background re-init behind JointReviewScreen', (tester) async {
      await tester.runAsync(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setPermissionGranted(true);
      });

      final darkFile = File(p.join(tempDocDir.path, 'cam_dark.jpg'));
      final darkImg = img.Image(width: 240, height: 240);
      img.fill(darkImg, color: img.ColorRgb8(8, 8, 8));
      darkFile.writeAsBytesSync(img.encodeJpg(darkImg));

      final validBoardBytes = File('test/fixtures/clean_tht_board_defect.jpg').readAsBytesSync();
      final validFile = File(p.join(tempDocDir.path, 'cam_valid_pcb.jpg'))..writeAsBytesSync(validBoardBytes);

      int captureTurn = 0;
      int initCount = 0;
      const fakeDesc = CameraDescription(
        name: 'back_0',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: CameraScanScreen(
              availableCamerasLoader: () async => const [fakeDesc],
              cameraControllerBuilder: (d, preset, {enableAudio = false, imageFormatGroup}) => _FakeCameraController(
                d,
                preset,
                enableAudio: enableAudio,
                imageFormatGroup: imageFormatGroup,
                onInitCalled: () => initCount++,
                onDisposeCalled: () {},
                onTakePicture: () async {
                  captureTurn++;
                  if (captureTurn == 1) {
                    // Take a copy because CameraScanScreen cleans up raw capture
                    final copyPath = p.join(tempDocDir.path, 'cap_dark_$captureTurn.jpg');
                    darkFile.copySync(copyPath);
                    return XFile(copyPath);
                  }
                  final copyPath = p.join(tempDocDir.path, 'cap_valid_$captureTurn.jpg');
                  validFile.copySync(copyPath);
                  return XFile(copyPath);
                },
              ),
            ),
          ),
        ),
      );

      for (int i = 0; i < 40; i++) {
        if (initCount == 1 && find.byIcon(Icons.camera_alt).evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(initCount, equals(1));

      // First capture (dark frame) -> quality dialog must show while processing lock holds until dismissed
      await tester.tap(find.byIcon(Icons.camera_alt));
      for (int i = 0; i < 40; i++) {
        if (find.text('Photo Needs Retake').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Photo Needs Retake'), findsOneWidget);
      expect(find.text('TURN ON FLASH'), findsOneWidget);
      await tester.tap(find.text('RETAKE'));
      for (int i = 0; i < 30; i++) {
        if (find.text('Photo Needs Retake').evaluate().isEmpty &&
            find.byType(ScanSweep).evaluate().isEmpty) {
          break;
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.text('Photo Needs Retake'), findsNothing);
      expect(find.byType(ScanSweep), findsNothing);

      // Second capture (real defect PCB) -> navigates to JointReviewScreen
      await tester.tap(find.byIcon(Icons.camera_alt));
      for (int i = 0; i < 80; i++) {
        if (find.byType(JointReviewScreen).evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(JointReviewScreen), findsOneWidget);
      final initCountAtPush = initCount;

      // Simulate app background/foreground cycle while JointReviewScreen is active:
      // CameraScanScreen is NOT the current route so it MUST NOT re-initialize camera in background!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      expect(initCount, equals(initCountAtPush));

      // Pop JointReviewScreen back -> camera re-initializes normally
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      for (int i = 0; i < 40; i++) {
        if (initCount > initCountAtPush) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(initCount, equals(initCountAtPush + 1));
    });

    test('3. AI worker dispose during startup rejects without hanging, and corrupt/<16px images do not crash', () async {
      final meta = await SolderModelMetadata.load();
      final worker = SoldyBackgroundWorker(metadata: meta);

      // Start worker and immediately dispose before startup completes -> must fail cleanly, never hang
      final pendingFuture = worker.analyzeLiveFrame(
        yPlaneBytes: Uint8List(64 * 64),
        width: 64,
        height: 64,
        bytesPerRow: 64,
      );
      final pendingCheck = expectLater(pendingFuture, throwsA(isA<StateError>()));
      await worker.dispose();
      await pendingCheck;

      // Corrupt bytes return INVALID_IMAGE cleanly in both precheck and full pipeline
      final corruptRes = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00, 0x11, 0x22]),
        stagingDirPath: p.join(tempDocDir.path, 'qc_staging'),
        metadata: meta,
      );
      expect(corruptRes.isQualityPass, isFalse);
      expect(corruptRes.qualityStatusCode, equals('INVALID_IMAGE'));

      final defects = await InspectionRepository(dbProvider: AppDatabase.instance).getAllDefectTypes();
      final ai = AIInferenceService(defectTypes: defects, modelEngine: SolderModelEngine(metadata: meta));

      // Tiny 10x10 image must not throw ArgumentError(lowerLimit > upperLimit) in _cropWithContext
      final tinyImg = img.Image(width: 10, height: 10);
      img.fill(tinyImg, color: img.ColorRgb8(120, 140, 120));
      final tinyRes = await ai.processMultiJointInspection(
        rawImageBytes: Uint8List.fromList(img.encodePng(tinyImg)),
        jointBoxes: const [NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.5, height: 0.5)],
      );
      expect(tinyRes.isQualityPass, isTrue);
      expect(tinyRes.inspection, isNotNull);

      // Rotate boundary clamping guarantees x+width <= 1.0 and y+height <= 1.0
      final rotated = SolderLocalizerService.rotateNormalizedBoxesForDisplay(
        const [NormalizedBoundingBox(x: 0.9, y: 0.9, width: 0.3, height: 0.3)],
        90,
      ).first;
      expect(rotated.x + rotated.width, lessThanOrEqualTo(1.0 + 1e-9));
      expect(rotated.y + rotated.height, lessThanOrEqualTo(1.0 + 1e-9));
    });

    test('4. Models, BoundingBox NaN guards, DefectTypeModel.toMap, and AppStrings NON_SOLDER', () {
      final nanBox = NormalizedBoundingBox.fromPixelRect(
        const Rect.fromLTWH(double.nan, 10, 20, 20),
        const Size(100, 100),
      );
      expect(nanBox, equals(const NormalizedBoundingBox(x: 0, y: 0, width: 0, height: 0)));

      const weirdBox = NormalizedBoundingBox(x: double.nan, y: 0.1, width: 0.2, height: 0.2);
      expect(weirdBox.calculateIoU(const NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.2, height: 0.2)), equals(0.0));

      const dt = DefectTypeModel(
        id: 6,
        defectCode: AppConstants.defectD5,
        defectName: 'Gas Pinhole',
        description: 'Gas crater',
        category: 'THERMAL',
        qualityStatus: 'FAIL',
      );
      expect(dt.toMap()['defect_code'], equals('D5_PINHOLE'));

      const joint = InspectionJointModel(
        jointIndex: 1,
        bbox: NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.1, height: 0.1),
        result: AppConstants.statusFail,
        defectTypeId: 2,
        defectType: dt,
        confidence: 0.9,
      );
      final cleared = joint.copyWith(result: AppConstants.statusUncertain, clearDefectType: true);
      expect(cleared.defectTypeId, isNull);
      expect(cleared.defectType, isNull);
      expect(cleared.toMap().containsKey('defect_type_id'), isTrue);
      expect(cleared.toMap()['defect_type_id'], isNull);

      final parsedInsp = InspectionModel.fromMap({
        'id': 1,
        'inspection_code': 'SL-MAP-01',
        'inspected_at': '2026-12-10T10:00:00',
        'total_joints': 2,
        'pass_count': 3, // out-of-range check
        'fail_count': 0,
        'uncertain_count': 0,
        'overall_result': 'PASS',
        'image_path': '',
        'model_version': 'Soldy-Net-V7',
        'total_inference_time_ms': 10,
        'manual_review_status': null,
      });
      expect(parsedInsp.manualReviewStatus, isFalse);
      expect(parsedInsp.passRate, equals(100.0));

      expect(AppStrings.defectName(AppConstants.defectNonSolder, 'en'), equals('Non-Solder Object'));
      expect(AppStrings.defectName(AppConstants.defectNonSolder, 'id'), equals('Objek Non-Solder'));
      expect(AppStrings.tr('multiJointMode', 'id'), equals('Pindai Multi-Solder PCB'));
      expect(AppStrings.reworkAdvice('D1_BRIDGE', false, 'id'), contains('penyedot timah'));
    });

    testWidgets('5. Reduce-motion, narrow AppLogo, unbounded AnimatedBar, History keyboard overflow & Settings rollback', (tester) async {
      // A. Widgets under disableAnimations=true + narrow container + NaN/unbounded AnimatedBar
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Column(
                children: [
                  const SizedBox(
                    width: 130,
                    child: AppLogo(size: 32, subtitle: 'PENGENDALI MUTU SOLDER ELEKTRONIKA'),
                  ),
                  const FadeSlideIn(index: 0, base: Duration.zero, child: Text('FADE_OK')),
                  const SizedBox(width: 120, child: AnimatedBar(fraction: double.nan, color: Colors.blue)),
                  const SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(height: 12, child: AnimatedBar(fraction: 0.5, color: Colors.green)),
                  ),
                  const SizedBox(width: 80, height: 80, child: ScanSweep()),
                  SoldyAvatarAnimated(
                    size: 56,
                    forceAmbientAnimationInTest: true,
                    onTap: () {},
                  ),
                  SoldyCoachBanner(
                    badge: 'TEST',
                    messages: const ['Only one tip'],
                    actionLabel: 'Very long action button label that must ellipsis cleanly',
                    onActionTap: () {},
                  ),
                  const SizedBox(
                    width: 100,
                    height: 100,
                    child: BoundingBoxOverlay(boxes: [NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.2, height: 0.2)]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('FADE_OK'), findsOneWidget);

      // B. HistoryScreen empty state inside short viewport (simulating open soft keyboard) does NOT overflow
      tester.view.physicalSize = const Size(360, 320);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repoContainer = ProviderContainer();
      addTearDown(repoContainer.dispose);
      await tester.runAsync(() async {
        await AppDatabase.instance.close();
        final db = await AppDatabase.instance.database;
        await db.delete('inspection_joints');
        await db.delete('inspections');
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: repoContainer,
          child: const MaterialApp(home: HistoryScreen()),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // C. SettingsScreen confidence .round() precision & operator save error rollback
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await tester.runAsync(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('confidence_threshold', '0.57');
      });
      final failRepo = _SlowOrFailingSettingsRepo(failSetSetting: true);
      final settingsContainer = ProviderContainer(
        overrides: [repositoryProvider.overrideWithValue(failRepo)],
      );
      addTearDown(settingsContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: settingsContainer,
          child: MaterialApp(key: UniqueKey(), home: const SettingsScreen()),
        ),
      );
      for (int i = 0; i < 30; i++) {
        if (find.text('57%').evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('57%'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit Workstation Name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Should Rollback');
      await tester.tap(find.text('Save'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      // Name rolled back to 'QC Technician' and error snackbar displayed
      expect(find.text('QC Technician'), findsOneWidget);
      expect(find.textContaining('Failed to save inspection'), findsOneWidget);
      await tester.runAsync(() async {
        await InspectionRepository(dbProvider: AppDatabase.instance).setSetting('confidence_threshold', '0.50');
      });

      // D. InspectionResultScreen disables Scan Another while saving is in progress
      final saveGate = Completer<int>();
      final lockContainer = ProviderContainer(
        overrides: [repositoryProvider.overrideWithValue(_SlowOrFailingSettingsRepo(saveCompleter: saveGate))],
      );
      addTearDown(lockContainer.dispose);

      final res = MultiSolderInferenceResult(
        isQualityPass: true,
        qualityMessage: 'OPTIMAL',
        totalLatencyMs: 10,
        inspection: InspectionModel(
          inspectionCode: 'SL-SAVE-LOCK',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 1,
          failCount: 0,
          uncertainCount: 0,
          overallResult: AppConstants.statusPass,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 10,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: lockContainer,
          child: MaterialApp(key: UniqueKey(), home: InspectionResultScreen(result: res)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to Log'));
      await tester.pump();
      expect(find.text('Saving...'), findsOneWidget);
      final scanAnotherBtn = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Scan Another'));
      expect(scanAnotherBtn.onPressed, isNull);
      saveGate.complete(99);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Scan Another')).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
