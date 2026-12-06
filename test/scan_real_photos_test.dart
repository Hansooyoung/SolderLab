// ignore_for_file: avoid_print
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/utils/image_quality_checker.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_localizer_service.dart';
import 'package:solderlab/services/ai/solder_model_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempDocDir = Directory.systemTemp.createTempSync('solderlab_real_photos_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => tempDocDir.path,
    );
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

  test(
    'PEMINDAIAN CITRA NYATA: Scan Multi-Fixture PCB Through-Hole & Quality Gate',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final repository = InspectionRepository();
      final defectTypes = await repository.getAllDefectTypes();
      final metadata = await SolderModelMetadata.load();
      final aiService = AIInferenceService(
        defectTypes: defectTypes,
        modelEngine: SolderModelEngine(metadata: metadata),
      );

      final List<Map<String, dynamic>> photoTestCases = [
        {
          'id': 'PCB-VAL-01 (Zhouyongbing Normal THT Board)',
          'path': 'test/fixtures/clean_tht_board_normal.jpg',
          'syntheticBlur': false,
          'expectQualityPass': true,
          'expectDefectCount': false,
        },
        {
          'id': 'PCB-VAL-02 (Zhouyongbing Multi-Defect Board)',
          'path': 'test/fixtures/clean_tht_board_defect.jpg',
          'syntheticBlur': false,
          'expectQualityPass': true,
          'expectDefectCount': true,
        },
        {
          'id': 'OPTICAL-BLUR-SYNTH (Synthetic Optical Blur Gate Test)',
          'path': 'test/fixtures/clean_tht_board_normal.jpg',
          'syntheticBlur': true,
          'expectQualityPass': false,
          'expectDefectCount': false,
        },
      ];

      int grandTotalScans = 0;
      int grandTotalJoints = 0;

      for (final testCase in photoTestCases) {
        final name = testCase['id'] as String;
        final filePath = testCase['path'] as String;
        final isSyntheticBlur = testCase['syntheticBlur'] as bool;
        final expectQualityPass = testCase['expectQualityPass'] as bool;
        final expectDefectCount = testCase['expectDefectCount'] as bool;
        final file = File(filePath);
        expect(file.existsSync(), isTrue, reason: 'Berkas foto $filePath harus ada');

        var rawBytes = file.readAsBytesSync();
        var decoded = img.decodeImage(rawBytes);
        expect(decoded, isNotNull);

        if (isSyntheticBlur) {
          decoded = img.gaussianBlur(decoded!, radius: 14);
          rawBytes = Uint8List.fromList(img.encodeJpg(decoded, quality: 90));
        }

        final quality = ImageQualityChecker.evaluateImage(decoded!);
        final detectedBoxes = SolderLocalizerService.detectSolderJoints(decoded);
        print(
          'FOTO: $name | ${decoded.width}x${decoded.height} | '
          'Quality=${quality.status} (${quality.blurScore.toStringAsFixed(1)}) | '
          'CV Boxes=${detectedBoxes.length}',
        );
        expect(quality.isAcceptable, equals(expectQualityPass), reason: 'Quality gate expectation mismatch for $name');

        final inferenceResult = await aiService.processMultiJointInspection(
          rawImageBytes: rawBytes,
          jointBoxes: detectedBoxes,
          boardType: AppConstants.boardGeneralPcb,
        );

        if (!expectQualityPass) {
          expect(inferenceResult.isQualityPass, isFalse);
          expect(inferenceResult.qualityStatusCode, equals('BLURRY'));
          grandTotalScans++;
          continue;
        }

        expect(inferenceResult.isQualityPass, isTrue);
        expect(inferenceResult.inspection, isNotNull);
        final inspection = inferenceResult.inspection!;
        expect(inspection.totalJoints, greaterThan(0));
        if (expectDefectCount) {
          expect(inspection.failCount, greaterThan(0), reason: 'Multi-defect fixture should flag failing joints');
        }

        final savedId = await repository.saveInspection(inspection);
        expect(savedId, greaterThan(0));

        grandTotalScans++;
        grandTotalJoints += inspection.totalJoints;
      }

      expect(grandTotalScans, equals(photoTestCases.length));
      expect(grandTotalJoints, greaterThanOrEqualTo(10));
    },
  );
}
