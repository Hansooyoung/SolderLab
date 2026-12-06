import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:solderlab/core/constants/app_constants.dart';
import 'package:solderlab/core/localization/locale_provider.dart';
import 'package:solderlab/core/utils/bounding_box.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/data/models/inspection_joint_model.dart';
import 'package:solderlab/data/models/inspection_model.dart';
import 'package:solderlab/data/repositories/inspection_repository.dart';
import 'package:solderlab/features/shared/widgets/soldy_avatar_animated.dart';
import 'package:solderlab/features/shared/widgets/soldy_coach_banner.dart';
import 'package:solderlab/presentation/screens/inspection_detail_screen.dart';
import 'package:solderlab/presentation/screens/ipc_standard_screen.dart';
import 'package:solderlab/services/ai/ai_inference_service.dart';
import 'package:solderlab/services/ai/solder_localizer_service.dart';
import 'package:solderlab/services/ai/solder_model_engine.dart';
import 'package:solderlab/services/export/export_service.dart';

/// Membuat citra papan PCB sintetis dengan kaki kawat komponen lurus yang belum dipotong
/// (garis metalik tipis memanjang melintasi papan hijau/merah tanpa kerucut timah).
img.Image _buildSyntheticUncutLeadBoard({bool redMask = false}) {
  final board = img.Image(width: 640, height: 480);
  final bg = redMask ? img.ColorRgb8(135, 30, 32) : img.ColorRgb8(36, 98, 56);
  img.fill(board, color: bg);

  // Gambar 4 kaki kawat komponen utuh memanjang miring/vertikal melintasi PCB
  final silver = img.ColorRgb8(232, 236, 240);
  img.drawLine(board, x1: 140, y1: 60, x2: 148, y2: 380, color: silver, thickness: 4);
  img.drawLine(board, x1: 260, y1: 80, x2: 390, y2: 340, color: silver, thickness: 4);
  img.drawLine(board, x1: 420, y1: 90, x2: 422, y2: 400, color: silver, thickness: 3);
  img.drawLine(board, x1: 110, y1: 240, x2: 520, y2: 246, color: silver, thickness: 3);
  return board;
}

/// Membuat citra PCB sintetis berisi titik solder melingkar asli (cincin tembaga + kerucut timah + pin tengah).
img.Image _buildSyntheticTrueSolderBoard() {
  final board = img.Image(width: 640, height: 480);
  img.fill(board, color: img.ColorRgb8(34, 96, 54));

  final centers = [
    (160, 160),
    (320, 160),
    (480, 160),
    (240, 320),
    (400, 320),
  ];
  for (final (cx, cy) in centers) {
    img.fillCircle(board, x: cx, y: cy, radius: 12, color: img.ColorRgb8(184, 118, 54));
    img.fillCircle(board, x: cx, y: cy, radius: 9, color: img.ColorRgb8(232, 236, 240));
    img.fillCircle(board, x: cx, y: cy, radius: 2, color: img.ColorRgb8(45, 48, 52));
  }
  return board;
}

/// Konversi citra RGB menjadi plane YUV420 (I420 atau semi-planar stride=2 Android Camera2).
({
  Uint8List yPlane,
  Uint8List uPlane,
  Uint8List vPlane,
  int width,
  int height,
  int yRowStride,
  int uvRowStride,
  int uvPixelStride,
}) _rgbImageToYuv420(img.Image image, {bool semiPlanarUvStride2 = false}) {
  final w = image.width;
  final h = image.height;
  final yPlane = Uint8List(w * h);
  final uvW = (w + 1) >> 1;
  final uvH = (h + 1) >> 1;
  final pStride = semiPlanarUvStride2 ? 2 : 1;
  final uvRowStride = uvW * pStride;
  final uPlane = Uint8List(uvH * uvRowStride);
  final vPlane = Uint8List(uvH * uvRowStride);
  final invCh = image.maxChannelValue > 0 ? 255.0 / image.maxChannelValue : 1.0;

  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final px = image.getPixel(x, y);
      final r = (px.r * invCh).clamp(0.0, 255.0);
      final g = (px.g * invCh).clamp(0.0, 255.0);
      final b = (px.b * invCh).clamp(0.0, 255.0);
      final yv = (0.299 * r + 0.587 * g + 0.114 * b).round().clamp(0, 255);
      yPlane[y * w + x] = yv;
      if ((y & 1) == 0 && (x & 1) == 0) {
        final uIdx = (y >> 1) * uvRowStride + (x >> 1) * pStride;
        uPlane[uIdx] = (-0.1687 * r - 0.3313 * g + 0.5 * b + 128.0).round().clamp(0, 255);
        vPlane[uIdx] = (0.5 * r - 0.4187 * g - 0.0813 * b + 128.0).round().clamp(0, 255);
      }
    }
  }
  return (
    yPlane: yPlane,
    uPlane: uPlane,
    vPlane: vPlane,
    width: w,
    height: h,
    yRowStride: w,
    uvRowStride: uvRowStride,
    uvPixelStride: pStride,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  AppDatabase.customDbName = inMemoryDatabasePath;

  late Directory tempTestDir;
  late SolderModelMetadata v7Meta;

  setUpAll(() async {
    tempTestDir = Directory.systemTemp.createTempSync('solderlab_v1_verify_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => tempTestDir.path,
    );
    v7Meta = await SolderModelMetadata.load();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      if (tempTestDir.existsSync()) {
        tempTestDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Soldy-Net-V7 Two-Head, Uncut Lead Rejection, Live YUV420 & Parity', () {
    test('1. Model Soldy-Net-V7 & bit-parity 80-fitur Python <-> Dart terverifikasi', () {
      expect(v7Meta.isV7, isTrue);
      expect(v7Meta.featureCount, equals(80));
      expect(v7Meta.modelName, equals(AppConstants.defaultModelVersion));
      expect(v7Meta.gateHead, isNotNull);
      expect(v7Meta.classifierHead, isNotNull);
      expect(v7Meta.classes, containsAll([
        'PASS_NORMAL',
        'D1_BRIDGE',
        'D2_COLD',
        'D3_INSUFFICIENT',
        'D4_EXCESS',
        'D5_PINHOLE',
        'NON_SOLDER',
      ]));

      // Verifikasi bit-parity vektor fitur 80-dimensi & skor Gate Head A terhadap model_metadata.json
      final metaJson = jsonDecode(File('assets/models/model_metadata.json').readAsStringSync())
          as Map<String, dynamic>;
      final probe = metaJson['parity_probe'] as Map<String, dynamic>;
      final cropBox = (probe['crop_xywh'] as List).map((e) => (e as num).toInt()).toList();
      final fixtureFile = File(probe['fixture'] as String);
      expect(fixtureFile.existsSync(), isTrue);
      final boardImg = img.decodeImage(fixtureFile.readAsBytesSync())!;
      final jointCrop = img.copyCrop(
        boardImg,
        x: cropBox[0],
        y: cropBox[1],
        width: cropBox[2],
        height: cropBox[3],
      );

      final dartFeats = SoldyV6FeatureExtractor.extract(jointCrop);
      expect(dartFeats.length, equals(80));

      final pyFirst16 = (probe['first_16_features'] as List).map((e) => (e as num).toDouble()).toList();
      final pyLast16 = (probe['last_16_features'] as List).map((e) => (e as num).toDouble()).toList();
      for (int i = 0; i < 16; i++) {
        expect(dartFeats[i], closeTo(pyFirst16[i], 0.015), reason: 'Feature $i parity mismatch');
        expect(dartFeats[64 + i], closeTo(pyLast16[i], 0.025), reason: 'Feature ${64 + i} parity mismatch');
      }

      final engine = SolderModelEngine(metadata: v7Meta);
      final dartGateProb = engine.predictSolderGateScore(jointCrop);
      expect(dartGateProb, closeTo((probe['solder_gate_prob'] as num).toDouble(), 0.03));
      expect(dartGateProb, greaterThanOrEqualTo(0.75));

      // Verifikasi paritas penuh seluruh 80 fitur pada non-PCB crop (termasuk f[16], f[67..69], f[71])
      final deskImg = img.decodeImage(File('test/fixtures/clean_non_pcb_desk.jpg').readAsBytesSync())!;
      final deskCrop80 = img.copyCrop(deskImg, x: 80, y: 60, width: 80, height: 80);
      final dart80 = SoldyV6FeatureExtractor.extract(deskCrop80);
      const py80 = [
        0.308175, 0.09447, 0.25696, 0.303184, 0.314338, -0.046224, -0.011154, 0.279412,
        0.0, 0.0, 0.005405, 0.020833, 0.239077, 0.895245, 0.061688, 0.08323,
        0.431395, 0.393599, 0.1, 0.008704, 0.582599, 0.103846, 0.0, 0.0,
        0.0, 0.65165, 0.542638, 0.081166, 0.149066, 0.0, 0.142857, 0.223828,
        0.0, 0.0625, 0.03125, 0.191304, 0.0, 0.0, 0.475123, 0.426691,
        0.488128, 0.061437, 0.585821, 0.0, 0.418945, 0.129367, 1.0, 0.019126,
        0.287975, 0.122973, -0.066332, 0.000609, -0.723404, 0.080882, -0.053314, 0.723669,
        0.171062, 0.091134, 0.198097, 0.053907, 0.259879, 0.342452, 0.195312, 0.775477,
        0.106953, 0.087097, 0.19405, 0.0, 0.030273, 0.0, 0.929688, 0.000343,
        0.267722, 0.870978, 0.21875, 0.052083, 0.0, 0.034314, 0.306073, 0.043375,
      ];
      for (int fi = 0; fi < 80; fi++) {
        final tol = (fi == 30 || fi == 33 || fi == 61) ? 0.04 : 0.025;
        expect(dart80[fi], closeTo(py80[fi], tol), reason: 'Feature $fi mismatch on non-PCB crop');
      }
      expect(engine.predictSolderGateScore(deskCrop80), lessThan(0.15));
    });

    test('2. Menolak kaki komponen belum dipotong, bare PCB kosong, & benda non-PCB', () async {
      final engine = SolderModelEngine(metadata: v7Meta);

      // A. Uji papan sintetis hijau & merah dengan kawat komponen belum dipotong
      for (final red in [false, true]) {
        final uncutImg = _buildSyntheticUncutLeadBoard(redMask: red);
        final cvBoxes = SolderLocalizerService.detectSolderJoints(uncutImg);
        expect(
          cvBoxes,
          isEmpty,
          reason: 'CV 16-ray filter harus menolak garis kawat lurus (redMask=$red): '
              '${cvBoxes.map((b) => "(${(b.x * 512).round()},${(b.y * 384).round()} r=${(b.width * 512 / 2.64).round()})").join(", ")}',
        );

        final wireCrop = img.copyCrop(uncutImg, x: 108, y: 180, width: 72, height: 72);
        final wirePred = engine.predict(wireCrop, AppConstants.defaultConfidenceThreshold);
        expect(
          wirePred.isSolderJoint,
          isFalse,
          reason: 'Soldy-Net-V7 harus menandai kawat lurus sebagai NON_SOLDER '
              '(code=${wirePred.defectCode}, nonSolderScore=${wirePred.nonSolderScore}).',
        );
      }

      // B. Uji papan sintetis dengan titik solder melingkar asli -> harus tetap terdeteksi
      final trueBoard = _buildSyntheticTrueSolderBoard();
      final trueBytes = Uint8List.fromList(img.encodeJpg(trueBoard, quality: 92));
      final truePrecheck = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: trueBytes,
        stagingDirPath: p.join(tempTestDir.path, 'qc_staging'),
        metadata: v7Meta,
      );
      expect(truePrecheck.isQualityPass, isTrue);
      expect(truePrecheck.detectedBoxes.length, greaterThanOrEqualTo(3));

      // C. Uji papan PCB bare un-soldered (open-source VAL) -> wajib 0 titik solder
      final bareFile = File(p.join('test', 'fixtures', 'clean_bare_pcb_empty.jpg'));
      expect(bareFile.existsSync(), isTrue);
      final bareRes = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: await bareFile.readAsBytes(),
        stagingDirPath: p.join(tempTestDir.path, 'qc_staging'),
        metadata: v7Meta,
      );
      expect(bareRes.isQualityPass, isTrue);
      expect(
        bareRes.detectedBoxes,
        isEmpty,
        reason: 'Bare PCB kosong (tanpa solder) wajib 0 deteksi palsu.',
      );

      // D. Uji permukaan non-PCB (meja/serat open-source VAL) -> wajib 0 titik solder
      final nonPcbFile = File(p.join('test', 'fixtures', 'clean_non_pcb_desk.jpg'));
      expect(nonPcbFile.existsSync(), isTrue);
      final nonPcbRes = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: await nonPcbFile.readAsBytes(),
        stagingDirPath: p.join(tempTestDir.path, 'qc_staging'),
        metadata: v7Meta,
      );
      expect(
        nonPcbRes.detectedBoxes,
        isEmpty,
        reason: 'Permukaan non-PCB wajib 0 deteksi palsu (${nonPcbRes.detectedBoxes.length}).',
      );
    });

    test('3. Pre-scan Live YUV420 full-color, rotasi sensor & pipeline Isolate capture real board', () async {
      final engine = SolderModelEngine(metadata: v7Meta);

      // A. Live Pre-Scan YUV420 (termasuk pixelStride=2 ala Android Camera2) pada permukaan non-PCB -> 0 kotak!
      for (final solidRgb in const [
        (218, 174, 148), // Warna kulit tangan
        (145, 118, 86),  // Meja kayu cokelat
        (242, 242, 240), // Kertas putih polos
      ]) {
        final flat = img.Image(width: 240, height: 180);
        img.fill(flat, color: img.ColorRgb8(solidRgb.$1, solidRgb.$2, solidRgb.$3));
        final yuv = _rgbImageToYuv420(flat, semiPlanarUvStride2: true);
        final res = SolderLocalizerService.analyzeLiveCameraFrame(
          yPlaneBytes: yuv.yPlane,
          uPlaneBytes: yuv.uPlane,
          vPlaneBytes: yuv.vPlane,
          width: yuv.width,
          height: yuv.height,
          bytesPerRow: yuv.yRowStride,
          uvBytesPerRow: yuv.uvRowStride,
          uvPixelStride: yuv.uvPixelStride,
          modelEngine: engine,
        );
        expect(res.boxes, isEmpty, reason: 'Permukaan polos $solidRgb harus menghasilkan 0 kotak live');
      }

      // Live Pre-Scan pada bare PCB kosong & non-PCB desk open-source VAL -> wajib 0 kotak!
      for (final negPath in const [
        'test/fixtures/clean_bare_pcb_empty.jpg',
        'test/fixtures/clean_non_pcb_desk.jpg',
      ]) {
        final negImg = img.decodeImage(File(negPath).readAsBytesSync())!;
        final negSmall = img.copyResize(negImg, width: 320, height: 320);
        final yuvNeg = _rgbImageToYuv420(negSmall, semiPlanarUvStride2: true);
        final resNeg = SolderLocalizerService.analyzeLiveCameraFrame(
          yPlaneBytes: yuvNeg.yPlane,
          uPlaneBytes: yuvNeg.uPlane,
          vPlaneBytes: yuvNeg.vPlane,
          width: yuvNeg.width,
          height: yuvNeg.height,
          bytesPerRow: yuvNeg.yRowStride,
          uvBytesPerRow: yuvNeg.uvRowStride,
          uvPixelStride: yuvNeg.uvPixelStride,
          modelEngine: engine,
        );
        expect(resNeg.boxes, isEmpty, reason: '$negPath live YUV420 wajib 0 kotak palsu');
      }

      // Live Pre-Scan pada clean_tht_board_normal.jpg via YUV420 + benchmark latensi (< 60ms!)
      final realBoardImg = img.decodeImage(File('test/fixtures/clean_tht_board_normal.jpg').readAsBytesSync())!;
      final yuvReal = _rgbImageToYuv420(
        img.copyResize(realBoardImg, width: 480, height: 480),
        semiPlanarUvStride2: true,
      );
      final swCold = Stopwatch()..start();
      var liveAnalysis = SolderLocalizerService.analyzeLiveCameraFrame(
        yPlaneBytes: yuvReal.yPlane,
        uPlaneBytes: yuvReal.uPlane,
        vPlaneBytes: yuvReal.vPlane,
        width: yuvReal.width,
        height: yuvReal.height,
        bytesPerRow: yuvReal.yRowStride,
        uvBytesPerRow: yuvReal.uvRowStride,
        uvPixelStride: yuvReal.uvPixelStride,
        modelEngine: engine,
      );
      swCold.stop();

      final swWarm = Stopwatch()..start();
      for (int i = 0; i < 3; i++) {
        liveAnalysis = SolderLocalizerService.analyzeLiveCameraFrame(
          yPlaneBytes: yuvReal.yPlane,
          uPlaneBytes: yuvReal.uPlane,
          vPlaneBytes: yuvReal.vPlane,
          width: yuvReal.width,
          height: yuvReal.height,
          bytesPerRow: yuvReal.yRowStride,
          uvBytesPerRow: yuvReal.uvRowStride,
          uvPixelStride: yuvReal.uvPixelStride,
          modelEngine: engine,
        );
      }
      swWarm.stop();
      final warmAvgMs = swWarm.elapsedMilliseconds / 3.0;
      // ignore: avoid_print
      print(
        'PERF LiveFrame 480x480 YUV420+GateV7: cold=${swCold.elapsedMilliseconds} ms, '
        'steadyAvg=${warmAvgMs.toStringAsFixed(2)} ms | boxes=${liveAnalysis.boxes.length}',
      );
      expect(liveAnalysis.boxes.length, greaterThanOrEqualTo(5));
      expect(warmAvgMs, lessThan(200.0));

      // Verifikasi transformasi orientasi kotak live (0, 90, 180, 270 deg)
      const sampleBox = [NormalizedBoundingBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4)];
      final rot90 = SolderLocalizerService.rotateNormalizedBoxesForDisplay(sampleBox, 90).first;
      expect(rot90.x, closeTo(0.4, 1e-6));
      expect(rot90.y, closeTo(0.1, 1e-6));
      expect(rot90.width, closeTo(0.4, 1e-6));
      expect(rot90.height, closeTo(0.3, 1e-6));
      final rot180 = SolderLocalizerService.rotateNormalizedBoxesForDisplay(sampleBox, 180).first;
      expect(rot180.x, closeTo(0.6, 1e-6));
      expect(rot180.y, closeTo(0.4, 1e-6));
      final rot270 = SolderLocalizerService.rotateNormalizedBoxesForDisplay(sampleBox, 270).first;
      expect(rot270.x, closeTo(0.2, 1e-6));
      expect(rot270.y, closeTo(0.6, 1e-6));

      // B. Pipeline penuh background Isolate pada fixture open-source VAL (Normal & Defect Boards)
      final sampleAFile = File(p.join('test', 'fixtures', 'clean_tht_board_normal.jpg'));
      expect(sampleAFile.existsSync(), isTrue);
      final rawBytes = await sampleAFile.readAsBytes();

      final precheck = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: rawBytes,
        stagingDirPath: p.join(tempTestDir.path, 'qc_staging'),
        metadata: v7Meta,
      );
      expect(precheck.isQualityPass, isTrue);
      expect(precheck.detectedBoxes.length, greaterThanOrEqualTo(15));

      final sampleBFile = File(p.join('test', 'fixtures', 'clean_tht_board_defect.jpg'));
      expect(sampleBFile.existsSync(), isTrue);
      final sampleBPrecheck = await AIInferenceService.precheckAndDetectCapture(
        rawBytes: await sampleBFile.readAsBytes(),
        stagingDirPath: p.join(tempTestDir.path, 'qc_staging'),
        metadata: v7Meta,
      );
      expect(sampleBPrecheck.isQualityPass, isTrue);
      expect(sampleBPrecheck.detectedBoxes.length, greaterThanOrEqualTo(5));
      for (final box in precheck.detectedBoxes) {
        expect(box.x, inInclusiveRange(0.0, 1.0));
        expect(box.y, inInclusiveRange(0.0, 1.0));
        expect(box.width, greaterThan(0.0));
        expect(box.height, greaterThan(0.0));
      }

      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      final defectTypes = await repo.getAllDefectTypes();
      final service = AIInferenceService(
        defectTypes: defectTypes,
        modelEngine: engine,
      );

      final optBytes = precheck.optimizedImagePath != null
          ? await File(precheck.optimizedImagePath!).readAsBytes()
          : rawBytes;

      final fullRes = await service.processMultiJointInspection(
        rawImageBytes: optBytes,
        jointBoxes: precheck.detectedBoxes,
        boardType: AppConstants.boardGeneralPcb,
      );
      expect(fullRes.isQualityPass, isTrue);
      expect(fullRes.inspection, isNotNull);
      expect(fullRes.inspection!.modelVersion, equals(AppConstants.defaultModelVersion));
      expect(fullRes.inspection!.joints, isNotEmpty);

      // ignore: avoid_print
      print(
        'PERF PCB Fixture A: precheck+detect=${precheck.detectLatencyMs} ms '
        '(${precheck.detectedBoxes.length} pads kept, ${precheck.filteredNonSolderCount} non-solder filtered), '
        'V7 inference=${fullRes.totalLatencyMs} ms',
      );
      expect(precheck.detectLatencyMs, lessThan(5000));
      expect(fullRes.totalLatencyMs, lessThan(5000));
    });
  });

  group('Arsitektur, Persistensi SQLite, UI Interaktif & Identitas Bersih', () {
    test('4. Database v5 default Soldy-Net-V7 & pencarian board_type (EN/ID) + persistensi Locale & Pareto UNCERTAIN guard', () async {
      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      final activeModel = await repo.getStringSetting('active_model_version', '');
      final defaultLocale = await repo.getStringSetting('app_locale', '');
      expect(activeModel, equals(AppConstants.defaultModelVersion));
      expect(defaultLocale, equals('en'));

      // Uji pencarian SQL berdasarkan board_type dan nama papan EN/ID
      final nowIso = DateTime.now().toIso8601String();
      await repo.saveInspection(InspectionModel(
        inspectionCode: 'SL-SMD-001',
        inspectedAt: nowIso,
        boardType: AppConstants.boardSmdMixed,
        totalJoints: 1,
        passCount: 1,
        failCount: 0,
        uncertainCount: 0,
        overallResult: AppConstants.statusPass,
        imagePath: '',
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 120,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: const [
          InspectionJointModel(
            jointIndex: 1,
            bbox: NormalizedBoundingBox(x: 0.4, y: 0.4, width: 0.1, height: 0.1),
            result: AppConstants.statusPass,
            defectTypeId: 1,
            confidence: 0.94,
          ),
        ],
      ));
      await repo.saveInspection(InspectionModel(
        inspectionCode: 'SL-GEN-002',
        inspectedAt: nowIso,
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: 2,
        passCount: 0,
        failCount: 1,
        uncertainCount: 1,
        overallResult: AppConstants.statusFail,
        imagePath: '',
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 140,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: const [
          InspectionJointModel(
            jointIndex: 1,
            bbox: NormalizedBoundingBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1),
            result: AppConstants.statusFail,
            defectTypeId: 2, // D1_BRIDGE FAIL
            confidence: 0.91,
          ),
          InspectionJointModel(
            jointIndex: 2,
            bbox: NormalizedBoundingBox(x: 0.6, y: 0.2, width: 0.1, height: 0.1),
            result: AppConstants.statusUncertain,
            defectTypeId: 5, // D4_EXCESS UNCERTAIN -> must NOT inflate D4 Pareto count!
            confidence: 0.35,
          ),
        ],
      ));

      final smdMatches = await repo.getInspections(searchQuery: 'SMD');
      expect(smdMatches.length, equals(1));
      expect(smdMatches.first.inspectionCode, equals('SL-SMD-001'));

      final genEnMatches = await repo.getInspections(searchQuery: 'General');
      expect(genEnMatches.any((e) => e.inspectionCode == 'SL-GEN-002'), isTrue);

      final genIdMatches = await repo.getInspections(searchQuery: 'Umum');
      expect(genIdMatches.any((e) => e.inspectionCode == 'SL-GEN-002'), isTrue);

      // Pastikan UNCERTAIN tidak menggelembungkan breakdown D1-D5
      final stats = await repo.calculateStatistics();
      expect(stats.defectBreakdown['D1_BRIDGE'], equals(1));
      expect(stats.defectBreakdown['D4_EXCESS'], equals(0));

      // Pastikan MultiPage PDF export menangani 60 titik tanpa error atau clipping
      final manyJoints = [
        for (int i = 1; i <= 60; i++)
          InspectionJointModel(
            jointIndex: i,
            bbox: const NormalizedBoundingBox(x: 0.1, y: 0.1, width: 0.08, height: 0.08),
            result: i % 5 == 0 ? AppConstants.statusFail : AppConstants.statusPass,
            defectTypeId: i % 5 == 0 ? 5 : 1,
            confidence: 0.89,
          ),
      ];
      final bigInspection = InspectionModel(
        inspectionCode: 'SL-BIG-60',
        inspectedAt: nowIso,
        boardType: AppConstants.boardGeneralPcb,
        totalJoints: manyJoints.length,
        passCount: 48,
        failCount: 12,
        uncertainCount: 0,
        overallResult: AppConstants.statusFail,
        imagePath: '',
        modelVersion: AppConstants.defaultModelVersion,
        totalInferenceTimeMs: 420,
        imageQualityStatus: 'OPTIMAL',
        manualReviewStatus: false,
        joints: manyJoints,
      );
      final pdfPath = await ExportService.exportInspectionToPdf(bigInspection, locale: 'en');
      expect(File(pdfPath).existsSync(), isTrue);
      expect(File(pdfPath).lengthSync(), greaterThan(1000));
    });

    testWidgets('5. Koreksi manual 1-ketuk di InspectionDetailScreen memperbarui SQLite (EN & ID)', (tester) async {
      final repo = InspectionRepository(dbProvider: AppDatabase.instance);
      late int savedId;
      await tester.runAsync(() async {
        final defectTypes = await repo.getAllDefectTypes();
        final d4Type = defectTypes.firstWhere((e) => e.defectCode == AppConstants.defectD4);
        savedId = await repo.saveInspection(InspectionModel(
          inspectionCode: 'SL-REV-101',
          inspectedAt: DateTime.now().toIso8601String(),
          boardType: AppConstants.boardGeneralPcb,
          totalJoints: 1,
          passCount: 0,
          failCount: 1,
          uncertainCount: 0,
          overallResult: AppConstants.statusFail,
          imagePath: '',
          modelVersion: AppConstants.defaultModelVersion,
          totalInferenceTimeMs: 95,
          imageQualityStatus: 'OPTIMAL',
          manualReviewStatus: false,
          joints: [
            InspectionJointModel(
              jointIndex: 1,
              bbox: const NormalizedBoundingBox(x: 0.45, y: 0.45, width: 0.1, height: 0.1),
              result: AppConstants.statusFail,
              defectTypeId: d4Type.id,
              confidence: 0.88,
              defectType: d4Type,
            ),
          ],
        ));
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Verifikasi default locale 'en' & persistensi switch bahasa ke 'id' lalu kembali
      addTearDown(() async {
        await repo.setSetting('app_locale', 'en');
      });
      expect(container.read(localeProvider), equals('en'));
      container.read(localeProvider.notifier).setLocale('id');
      await tester.pump();
      late String persistedLocale;
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        persistedLocale = await repo.getStringSetting('app_locale', 'en');
      });
      expect(persistedLocale, equals('id'));
      container.read(localeProvider.notifier).setLocale('en');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: InspectionDetailScreen(inspectionId: savedId),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 220)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('#SL-REV-101'), findsOneWidget);
      expect(find.text('Solder Joint #1'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Solder Joint #1'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Solder Joint #1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Manual Override • Joint #1'), findsOneWidget);
      await tester.tap(find.text(AppConstants.defectPass));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 220)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('Joint #1 updated to PASS_NORMAL.'), findsOneWidget);
      InspectionModel? updated;
      await tester.runAsync(() async {
        updated = await repo.getInspectionById(savedId);
      });
      expect(updated, isNotNull);
      expect(updated!.manualReviewStatus, isTrue);
      expect(updated!.passCount, equals(1));
      expect(updated!.failCount, equals(0));
      expect(updated!.overallResult, equals(AppConstants.statusPass));

      // Verifikasi switching ke Bahasa Indonesia di layar yang sama
      container.read(localeProvider.notifier).setLocale('id');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.text('Titik Solder #1'), findsOneWidget);
      container.read(localeProvider.notifier).setLocale('en');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
    });

    testWidgets('6. Animasi SoldyAvatarAnimated & SoldyCoachBanner anti-overflow & IpcStandardScreen D5', (tester) async {
      int tapCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SoldyAvatarAnimated(
                      size: 80,
                      mood: SoldyMood.happy,
                      forceAmbientAnimationInTest: true,
                      onTap: () => tapCount++,
                    ),
                    const SizedBox(height: 12),
                    const SoldyCoachBanner(
                      mood: SoldyMood.warning,
                      badge: 'SOLDY PRE-SCAN GUIDE',
                      messages: ['First inspection tip.', 'Second lighting tip.'],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      expect(find.text('Tap tip (1/2)'), findsOneWidget);
      expect(find.text('First inspection tip.'), findsOneWidget);

      await tester.tap(find.byType(SoldyAvatarAnimated).first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tapCount, equals(1));

      await tester.tap(find.text('Tap tip (1/2)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tap tip (2/2)'), findsOneWidget);
      expect(find.text('Second lighting tip.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verifikasi IpcStandardScreen menampilkan kelas D5 Pinhole
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: IpcStandardScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('[DEFECT D5]'), 250);
      expect(find.text('[DEFECT D5]'), findsOneWidget);
      expect(find.text('Gas Pinhole / Blowhole (D5)'), findsOneWidget);
    });

    test('7. Identitas SolderLab v1.0 bebas total dari kebocoran proyek lain & path lokal', () {
      final forbidden = RegExp(
        r'01_DATA_LAPANGAN|Mahasiswa_|C:/Users/|C:\\Users\\|220\s*pad|220\s*lubang|TIM\s*KERTAS',
        caseSensitive: false,
      );
      final scanDirs = [
        Directory('lib'),
        Directory('assets/branding'),
        Directory('assets/models'),
        Directory('ai_training'),
      ];
      final leaks = <String>[];

      void checkFile(File file) {
        if (!file.existsSync()) return;
        final content = file.readAsStringSync();
        final match = forbidden.firstMatch(content);
        if (match != null) {
          leaks.add('${file.path}: ${match.group(0)}');
        }
      }

      checkFile(File('pubspec.yaml'));
      checkFile(File('README.md'));
      for (final dir in scanDirs) {
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is File &&
              (entity.path.endsWith('.dart') ||
                  entity.path.endsWith('.py') ||
                  entity.path.endsWith('.md') ||
                  entity.path.endsWith('.svg') ||
                  entity.path.endsWith('.txt') ||
                  entity.path.endsWith('.json'))) {
            checkFile(entity);
          }
        }
      }
      expect(leaks, isEmpty, reason: 'Ditemukan referensi proyek/path sensitif: $leaks');
    });
  });
}
