import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/bounding_box.dart';
import '../../core/utils/image_quality_checker.dart';
import '../../data/models/defect_type_model.dart';
import '../../data/models/inspection_joint_model.dart';
import '../../data/models/inspection_model.dart';
import 'solder_localizer_service.dart';
import 'solder_model_engine.dart';

/// Hasil prapemeriksaan tangkapan kamera + deteksi titik bebas kaki komponen di background Isolate.
class CapturePrecheckResult {
  final bool isQualityPass;
  final String qualityStatusCode;
  final String qualityMessage;
  final List<NormalizedBoundingBox> detectedBoxes;
  final int rawCandidatesCount;
  final int filteredNonSolderCount;
  final String? optimizedImagePath;
  final int detectLatencyMs;

  const CapturePrecheckResult({
    required this.isQualityPass,
    this.qualityStatusCode = 'OPTIMAL',
    required this.qualityMessage,
    required this.detectedBoxes,
    this.rawCandidatesCount = 0,
    this.filteredNonSolderCount = 0,
    this.optimizedImagePath,
    required this.detectLatencyMs,
  });
}

/// Hasil Lengkap Pipeline Inferensi Multi-Sambungan Solder pada Satu Papan PCB
class MultiSolderInferenceResult {
  final bool isQualityPass;
  final String qualityStatusCode;
  final String qualityMessage;
  final InspectionModel? inspection;
  final String? annotatedImagePath;
  final int totalLatencyMs;
  final int filteredNonSolderCount;

  const MultiSolderInferenceResult({
    required this.isQualityPass,
    this.qualityStatusCode = 'OPTIMAL',
    required this.qualityMessage,
    this.inspection,
    this.annotatedImagePath,
    required this.totalLatencyMs,
    this.filteredNonSolderCount = 0,
  });
}

/// Worker Isolate persisten agar bobot Soldy-Net-V7 (~150k node) dimuat 1x di worker heap
/// dan tidak pernah diserialisasi ulang tiap frame live atau scan foto.
class SoldyBackgroundWorker {
  final SolderModelMetadata metadata;
  Isolate? _isolate;
  ReceivePort? _hostPort;
  ReceivePort? _errorPort;
  ReceivePort? _exitPort;
  SendPort? _workerPort;
  Completer<void>? _readyCompleter;
  int _nextReqId = 1;
  bool _disposed = false;

  final Map<int, ({Completer<dynamic> completer, void Function(int done, int total)? onProgress})> _pending = {};

  SoldyBackgroundWorker({required this.metadata});

  void _failAllPending(Object error) {
    final pendingList = _pending.values.toList();
    _pending.clear();
    for (final entry in pendingList) {
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(error);
      }
    }
  }

  void _cleanupPortsAndIsolate() {
    _workerPort = null;
    _hostPort?.close();
    _hostPort = null;
    _errorPort?.close();
    _errorPort = null;
    _exitPort?.close();
    _exitPort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }

  Future<void> _ensureStarted() async {
    if (_disposed) throw StateError('SoldyBackgroundWorker is disposed');
    if (_workerPort != null) return;
    if (_readyCompleter != null) return _readyCompleter!.future;

    final ready = Completer<void>();
    ready.future.ignore();
    _readyCompleter = ready;
    final hostPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    _hostPort = hostPort;
    _errorPort = errorPort;
    _exitPort = exitPort;

    hostPort.listen((dynamic message) {
      if (message is SendPort) {
        _workerPort = message;
        if (!ready.isCompleted) ready.complete();
        return;
      }
      if (message is Map) {
        final int id = message['id'] as int;
        final String type = message['type'] as String;
        if (type == 'progress') {
          _pending[id]?.onProgress?.call(message['done'] as int, message['total'] as int);
        } else if (type == 'result') {
          final entry = _pending.remove(id);
          entry?.completer.complete(message['data']);
        } else if (type == 'error') {
          final entry = _pending.remove(id);
          entry?.completer.completeError(StateError('${message['error']}'));
        }
      }
    });

    errorPort.listen((dynamic err) {
      final stateErr = StateError('SoldyBackgroundWorker uncaught isolate error: $err');
      if (!ready.isCompleted) ready.completeError(stateErr);
      _readyCompleter = null;
      _cleanupPortsAndIsolate();
      _failAllPending(stateErr);
    });

    exitPort.listen((dynamic _) {
      if (!_disposed) {
        final exitErr = StateError('SoldyBackgroundWorker exited unexpectedly');
        if (!ready.isCompleted) ready.completeError(exitErr);
        _readyCompleter = null;
        _cleanupPortsAndIsolate();
        _failAllPending(exitErr);
      }
    });

    try {
      _isolate = await Isolate.spawn(
        _workerEntryPoint,
        (hostPort.sendPort, metadata),
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
      );
      if (_disposed) {
        _isolate?.kill(priority: Isolate.immediate);
        _isolate = null;
        throw StateError('SoldyBackgroundWorker disposed during startup');
      }
      await ready.future;
    } catch (e) {
      if (!ready.isCompleted) ready.completeError(e);
      if (!_disposed) {
        _readyCompleter = null;
        _cleanupPortsAndIsolate();
        _failAllPending(e);
      }
      rethrow;
    }
  }

  Future<LiveFrameAnalysis> analyzeLiveFrame({
    required Uint8List yPlaneBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    Uint8List? uPlaneBytes,
    Uint8List? vPlaneBytes,
    int? uvBytesPerRow,
    int? uvPixelStride,
    bool isBgra = false,
    int maxJoints = AppConstants.maxJointsLivePreview,
  }) async {
    await _ensureStarted();
    final port = _workerPort;
    if (_disposed || port == null) throw StateError('SoldyBackgroundWorker unavailable');
    final int id = _nextReqId++;
    final completer = Completer<dynamic>();
    _pending[id] = (completer: completer, onProgress: null);

    port.send({
      'id': id,
      'cmd': 'live',
      'y': TransferableTypedData.fromList([yPlaneBytes]),
      'u': uPlaneBytes != null ? TransferableTypedData.fromList([uPlaneBytes]) : null,
      'v': vPlaneBytes != null ? TransferableTypedData.fromList([vPlaneBytes]) : null,
      'w': width,
      'h': height,
      'yStride': bytesPerRow,
      'uvStride': uvBytesPerRow,
      'uvPixelStride': uvPixelStride,
      'isBgra': isBgra,
      'maxJoints': maxJoints,
    });

    return (await completer.future) as LiveFrameAnalysis;
  }

  Future<CapturePrecheckResult> precheckAndDetectCapture({
    required Uint8List rawBytes,
    required String stagingDirPath,
    double blurThreshold = AppConstants.defaultBlurThreshold,
    String locale = 'en',
  }) async {
    await _ensureStarted();
    final port = _workerPort;
    if (_disposed || port == null) throw StateError('SoldyBackgroundWorker unavailable');
    final int id = _nextReqId++;
    final completer = Completer<dynamic>();
    _pending[id] = (completer: completer, onProgress: null);

    port.send({
      'id': id,
      'cmd': 'precheck',
      'raw': TransferableTypedData.fromList([rawBytes]),
      'stagingDir': stagingDirPath,
      'blurThreshold': blurThreshold,
      'locale': locale,
    });

    return (await completer.future) as CapturePrecheckResult;
  }

  Future<MultiSolderInferenceResult> processMultiJointInspection({
    required Uint8List rawImageBytes,
    required List<NormalizedBoundingBox> jointBoxes,
    required String boardType,
    required double confidenceThreshold,
    required bool isRework,
    int? parentInspectionId,
    required double blurThreshold,
    required String stagingDirPath,
    required List<DefectTypeModel> defectTypes,
    required String uuid,
    required String nowIso,
    required String dateTag,
    List<bool>? manualBoxFlags,
    String locale = 'en',
    void Function(int done, int total)? onProgress,
  }) async {
    await _ensureStarted();
    final port = _workerPort;
    if (_disposed || port == null) throw StateError('SoldyBackgroundWorker unavailable');
    final int id = _nextReqId++;
    final completer = Completer<dynamic>();
    _pending[id] = (completer: completer, onProgress: onProgress);

    port.send({
      'id': id,
      'cmd': 'inspect',
      'raw': TransferableTypedData.fromList([rawImageBytes]),
      'boxes': jointBoxes,
      'boardType': boardType,
      'confidenceThreshold': confidenceThreshold,
      'isRework': isRework,
      'parentInspectionId': parentInspectionId,
      'blurThreshold': blurThreshold,
      'stagingDir': stagingDirPath,
      'defectTypes': defectTypes,
      'uuid': uuid,
      'nowIso': nowIso,
      'dateTag': dateTag,
      'manualFlags': manualBoxFlags,
      'locale': locale,
    });

    return (await completer.future) as MultiSolderInferenceResult;
  }

  Future<void> dispose() async {
    _disposed = true;
    final pendingReady = _readyCompleter;
    _readyCompleter = null;
    if (pendingReady != null && !pendingReady.isCompleted) {
      pendingReady.completeError(StateError('SoldyBackgroundWorker disposed'));
    }
    _failAllPending(StateError('SoldyBackgroundWorker disposed'));
    _cleanupPortsAndIsolate();
  }

  static void _workerEntryPoint((SendPort, SolderModelMetadata) init) {
    final SendPort hostPort = init.$1;
    final SolderModelMetadata metadata = init.$2;
    final SolderModelEngine engine = SolderModelEngine(metadata: metadata);
    final ReceivePort workerRx = ReceivePort();
    hostPort.send(workerRx.sendPort);

    workerRx.listen((dynamic rawMsg) {
      if (rawMsg is! Map) return;
      final int id = rawMsg['id'] as int;
      final String cmd = rawMsg['cmd'] as String;
      try {
        if (cmd == 'live') {
          final y = (rawMsg['y'] as TransferableTypedData).materialize().asUint8List();
          final uT = rawMsg['u'] as TransferableTypedData?;
          final vT = rawMsg['v'] as TransferableTypedData?;
          final res = SolderLocalizerService.analyzeLiveCameraFrame(
            yPlaneBytes: y,
            width: rawMsg['w'] as int,
            height: rawMsg['h'] as int,
            bytesPerRow: rawMsg['yStride'] as int,
            uPlaneBytes: uT?.materialize().asUint8List(),
            vPlaneBytes: vT?.materialize().asUint8List(),
            uvBytesPerRow: rawMsg['uvStride'] as int?,
            uvPixelStride: rawMsg['uvPixelStride'] as int?,
            isBgra: rawMsg['isBgra'] as bool,
            maxJoints: rawMsg['maxJoints'] as int,
            modelEngine: engine,
          );
          hostPort.send({'id': id, 'type': 'result', 'data': res});
        } else if (cmd == 'precheck') {
          final raw = (rawMsg['raw'] as TransferableTypedData).materialize().asUint8List();
          final res = AIInferenceService._executePrecheckSync(
            rawBytes: raw,
            stagingDirPath: rawMsg['stagingDir'] as String,
            blurThreshold: rawMsg['blurThreshold'] as double,
            metadata: metadata,
            engine: engine,
            locale: rawMsg['locale'] as String,
          );
          hostPort.send({'id': id, 'type': 'result', 'data': res});
        } else if (cmd == 'inspect') {
          final raw = (rawMsg['raw'] as TransferableTypedData).materialize().asUint8List();
          final res = AIInferenceService._executePipelineSync(
            rawImageBytes: raw,
            jointBoxes: rawMsg['boxes'] as List<NormalizedBoundingBox>,
            boardType: rawMsg['boardType'] as String,
            confidenceThreshold: rawMsg['confidenceThreshold'] as double,
            isRework: rawMsg['isRework'] as bool,
            parentInspectionId: rawMsg['parentInspectionId'] as int?,
            blurThreshold: rawMsg['blurThreshold'] as double,
            stagingDirPath: rawMsg['stagingDir'] as String,
            metadata: metadata,
            engine: engine,
            defectTypes: rawMsg['defectTypes'] as List<DefectTypeModel>,
            uuid: rawMsg['uuid'] as String,
            nowIso: rawMsg['nowIso'] as String,
            dateTag: rawMsg['dateTag'] as String,
            manualBoxFlags: rawMsg['manualFlags'] as List<bool>?,
            locale: rawMsg['locale'] as String,
            onProgress: (done, total) {
              hostPort.send({'id': id, 'type': 'progress', 'done': done, 'total': total});
            },
          );
          hostPort.send({'id': id, 'type': 'result', 'data': res});
        }
      } catch (e) {
        hostPort.send({'id': id, 'type': 'error', 'error': e.toString()});
      }
    });
  }
}

/// Service AI Inferensi Solder (`Soldy-Net-V7` + Persistent Background Isolate Execution)
class AIInferenceService {
  final List<DefectTypeModel> defectTypes;
  final SolderModelEngine modelEngine;
  final SoldyBackgroundWorker? worker;

  AIInferenceService({
    required this.defectTypes,
    SolderModelEngine? modelEngine,
    this.worker,
  }) : modelEngine = modelEngine ?? SolderModelEngine(metadata: SolderModelMetadata.defaultEmbedded());

  /// Pra-analisis tangkapan kamera pada background Isolate:
  /// decode tunggal, cek kualitas optik, downscale maks 1600px, lokalisasi PCB, & prafilter kaki komponen.
  static Future<CapturePrecheckResult> precheckAndDetectCapture({
    required Uint8List rawBytes,
    required String stagingDirPath,
    double blurThreshold = AppConstants.defaultBlurThreshold,
    SolderModelMetadata? metadata,
    SoldyBackgroundWorker? worker,
    String locale = 'en',
  }) async {
    if (worker != null) {
      return worker.precheckAndDetectCapture(
        rawBytes: rawBytes,
        stagingDirPath: stagingDirPath,
        blurThreshold: blurThreshold,
        locale: locale,
      );
    }

    return Isolate.run(() {
      return _executePrecheckSync(
        rawBytes: rawBytes,
        stagingDirPath: stagingDirPath,
        blurThreshold: blurThreshold,
        metadata: metadata,
        locale: locale,
      );
    });
  }

  static img.Image? _safeDecodeImage(Uint8List rawBytes) {
    if (rawBytes.isEmpty) return null;
    try {
      return img.decodeImage(rawBytes);
    } catch (_) {
      return null;
    }
  }

  static img.Image _orientIfNeeded(img.Image decoded) {
    if (decoded.exif.imageIfd.hasOrientation && decoded.exif.imageIfd.orientation != 1) {
      return img.bakeOrientation(decoded);
    }
    return decoded;
  }

  static CapturePrecheckResult _executePrecheckSync({
    required Uint8List rawBytes,
    required String stagingDirPath,
    required double blurThreshold,
    SolderModelMetadata? metadata,
    SolderModelEngine? engine,
    String locale = 'en',
  }) {
    final sw = Stopwatch()..start();
    final decoded = _safeDecodeImage(rawBytes);
    if (decoded == null) {
      return CapturePrecheckResult(
        isQualityPass: false,
        qualityStatusCode: 'INVALID_IMAGE',
        qualityMessage: locale == 'id'
            ? 'Gagal membaca piksel citra kamera.'
            : 'Failed to decode camera image pixels.',
        detectedBoxes: const [],
        detectLatencyMs: sw.elapsedMilliseconds,
      );
    }

    final oriented = _orientIfNeeded(decoded);
    final quality = ImageQualityChecker.evaluateImage(
      oriented,
      blurThreshold: blurThreshold,
      locale: locale,
    );
    if (!quality.isAcceptable) {
      return CapturePrecheckResult(
        isQualityPass: false,
        qualityStatusCode: quality.statusCode,
        qualityMessage: quality.message,
        detectedBoxes: const [],
        detectLatencyMs: sw.elapsedMilliseconds,
      );
    }

    // Resample maks 1600px sisi panjang untuk menghindari decode ulang 12MP yang lambat
    final longSide = math.max(oriented.width, oriented.height);
    final img.Image working = longSide > 1600
        ? img.copyResize(
            oriented,
            width: oriented.width >= oriented.height ? 1600 : (oriented.width * 1600 / longSide).round(),
            height: oriented.height > oriented.width ? 1600 : (oriented.height * 1600 / longSide).round(),
            interpolation: img.Interpolation.linear,
          )
        : oriented;

    final stagingDir = Directory(stagingDirPath);
    if (!stagingDir.existsSync()) stagingDir.createSync(recursive: true);
    final optimizedPath = p.join(stagingDirPath, 'capture_opt_${DateTime.now().millisecondsSinceEpoch}.jpg');
    File(optimizedPath).writeAsBytesSync(img.encodeJpg(working, quality: 90));

    final rawBoxes = SolderLocalizerService.detectSolderJoints(working);
    final keptBoxes = <NormalizedBoundingBox>[];
    int filtered = 0;

    final effectiveMeta = engine?.metadata ?? metadata;
    if (effectiveMeta != null && (effectiveMeta.isV7 || effectiveMeta.isV6) && rawBoxes.isNotEmpty) {
      final activeEngine = engine ?? SolderModelEngine(metadata: effectiveMeta);
      final double gateThr = effectiveMeta.gateHead?.threshold ?? 0.45;
      final List<(double, NormalizedBoundingBox)> scoredKept = [];
      for (final box in rawBoxes) {
        final crop = _cropWithContext(working, box, padRatio: 1.0);
        final solderScore = activeEngine.predictSolderGateScore(crop);
        if (solderScore < gateThr) {
          filtered++;
        } else {
          scoredKept.add((solderScore, box));
        }
      }
      // Hilangkan duplikat overlap tinggi agar tiap titik solder muncul 1 box presisi
      scoredKept.sort((a, b) => b.$1.compareTo(a.$1));
      for (final item in scoredKept) {
        final dup = keptBoxes.any((prev) => prev.calculateIoU(item.$2) > 0.42);
        if (!dup) {
          keptBoxes.add(item.$2);
        } else {
          filtered++;
        }
      }
    } else {
      keptBoxes.addAll(rawBoxes);
    }

    return CapturePrecheckResult(
      isQualityPass: true,
      qualityStatusCode: quality.statusCode,
      qualityMessage: quality.message,
      detectedBoxes: keptBoxes,
      rawCandidatesCount: rawBoxes.length,
      filteredNonSolderCount: filtered,
      optimizedImagePath: optimizedPath,
      detectLatencyMs: sw.elapsedMilliseconds,
    );
  }

  /// Wrapper kompatibel dengan pemanggilan antarmuka pemindaian
  Future<MultiSolderInferenceResult> analyzeMultiJoints({
    required Uint8List imageBytes,
    required String originalImagePath,
    required String boardType,
    required List<NormalizedBoundingBox> boxes,
    bool isRework = false,
    int? parentInspectionId,
    double confidenceThreshold = AppConstants.defaultConfidenceThreshold,
    double blurThreshold = AppConstants.defaultBlurThreshold,
    List<bool>? manualBoxFlags,
    String locale = 'en',
    void Function(int done, int total)? onProgress,
  }) {
    return processMultiJointInspection(
      rawImageBytes: imageBytes,
      jointBoxes: boxes,
      boardType: boardType,
      isRework: isRework,
      parentInspectionId: parentInspectionId,
      confidenceThreshold: confidenceThreshold,
      blurThreshold: blurThreshold,
      manualBoxFlags: manualBoxFlags,
      locale: locale,
      onProgress: onProgress,
    );
  }

  /// Pipeline inspeksi penuh pada background Isolate dengan streaming progres per-titik.
  Future<MultiSolderInferenceResult> processMultiJointInspection({
    required Uint8List rawImageBytes,
    required List<NormalizedBoundingBox> jointBoxes,
    String boardType = AppConstants.boardGeneralPcb,
    double confidenceThreshold = AppConstants.defaultConfidenceThreshold,
    bool isRework = false,
    int? parentInspectionId,
    double blurThreshold = AppConstants.defaultBlurThreshold,
    List<bool>? manualBoxFlags,
    String locale = 'en',
    void Function(int done, int total)? onProgress,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final stagingDir = p.join(appDir.path, 'qc_staging');
    final metadata = modelEngine.metadata;
    final defectList = defectTypes;
    final uuid = const Uuid().v4();
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final dateTag = DateFormat('yyyyMMdd').format(now);

    onProgress?.call(0, math.max(1, jointBoxes.length));

    if (worker != null) {
      return worker!.processMultiJointInspection(
        rawImageBytes: rawImageBytes,
        jointBoxes: jointBoxes,
        boardType: boardType,
        confidenceThreshold: confidenceThreshold,
        isRework: isRework,
        parentInspectionId: parentInspectionId,
        blurThreshold: blurThreshold,
        stagingDirPath: stagingDir,
        defectTypes: defectList,
        uuid: uuid,
        nowIso: nowIso,
        dateTag: dateTag,
        manualBoxFlags: manualBoxFlags,
        locale: locale,
        onProgress: onProgress,
      );
    }

    // One-shot Isolate.spawn dengan ReceivePort untuk streaming progres nyata pada instance standalone
    final rxPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final completer = Completer<MultiSolderInferenceResult>();
    Isolate? tempIsolate;

    rxPort.listen((dynamic msg) {
      if (msg is Map) {
        final type = msg['type'] as String;
        if (type == 'progress') {
          onProgress?.call(msg['done'] as int, msg['total'] as int);
        } else if (type == 'result') {
          if (!completer.isCompleted) {
            completer.complete(msg['data'] as MultiSolderInferenceResult);
          }
        } else if (type == 'error') {
          if (!completer.isCompleted) {
            completer.completeError(StateError('${msg['error']}'));
          }
        }
      }
    });

    errorPort.listen((dynamic err) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('One-shot inspection isolate error: $err'));
      }
    });

    exitPort.listen((dynamic _) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('One-shot inspection isolate exited without result'));
      }
    });

    try {
      tempIsolate = await Isolate.spawn(
        _oneShotInspectEntry,
        (
          rxPort.sendPort,
          TransferableTypedData.fromList([rawImageBytes]),
          jointBoxes,
          boardType,
          confidenceThreshold,
          isRework,
          parentInspectionId,
          blurThreshold,
          stagingDir,
          metadata,
          defectList,
          uuid,
          nowIso,
          dateTag,
          manualBoxFlags,
          locale,
        ),
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
      );
      return await completer.future;
    } finally {
      rxPort.close();
      errorPort.close();
      exitPort.close();
      tempIsolate?.kill(priority: Isolate.immediate);
    }
  }

  static void _oneShotInspectEntry(
    (
      SendPort,
      TransferableTypedData,
      List<NormalizedBoundingBox>,
      String,
      double,
      bool,
      int?,
      double,
      String,
      SolderModelMetadata,
      List<DefectTypeModel>,
      String,
      String,
      String,
      List<bool>?,
      String,
    ) args,
  ) {
    final sendPort = args.$1;
    try {
      final rawBytes = args.$2.materialize().asUint8List();
      final res = _executePipelineSync(
        rawImageBytes: rawBytes,
        jointBoxes: args.$3,
        boardType: args.$4,
        confidenceThreshold: args.$5,
        isRework: args.$6,
        parentInspectionId: args.$7,
        blurThreshold: args.$8,
        stagingDirPath: args.$9,
        metadata: args.$10,
        defectTypes: args.$11,
        uuid: args.$12,
        nowIso: args.$13,
        dateTag: args.$14,
        manualBoxFlags: args.$15,
        locale: args.$16,
        onProgress: (done, total) {
          sendPort.send({'type': 'progress', 'done': done, 'total': total});
        },
      );
      sendPort.send({'type': 'result', 'data': res});
    } catch (e) {
      sendPort.send({'type': 'error', 'error': e.toString()});
    }
  }

  static MultiSolderInferenceResult _executePipelineSync({
    required Uint8List rawImageBytes,
    required List<NormalizedBoundingBox> jointBoxes,
    required String boardType,
    required double confidenceThreshold,
    required bool isRework,
    int? parentInspectionId,
    required double blurThreshold,
    required String stagingDirPath,
    required SolderModelMetadata metadata,
    SolderModelEngine? engine,
    required List<DefectTypeModel> defectTypes,
    required String uuid,
    required String nowIso,
    required String dateTag,
    List<bool>? manualBoxFlags,
    String locale = 'en',
    void Function(int done, int total)? onProgress,
  }) {
    final stopwatch = Stopwatch()..start();

    final decoded = _safeDecodeImage(rawImageBytes);
    if (decoded == null) {
      return MultiSolderInferenceResult(
        isQualityPass: false,
        qualityStatusCode: 'INVALID_IMAGE',
        qualityMessage: locale == 'id'
            ? 'Gagal mendekode piksel gambar.'
            : 'Failed to decode image pixels.',
        totalLatencyMs: stopwatch.elapsedMilliseconds,
      );
    }

    final originalImage = _orientIfNeeded(decoded);
    final qualityCheck = ImageQualityChecker.evaluateImage(
      originalImage,
      blurThreshold: blurThreshold,
      locale: locale,
    );
    if (!qualityCheck.isAcceptable) {
      return MultiSolderInferenceResult(
        isQualityPass: false,
        qualityStatusCode: qualityCheck.statusCode,
        qualityMessage: qualityCheck.message,
        totalLatencyMs: stopwatch.elapsedMilliseconds,
      );
    }

    final activeEngine = engine ?? SolderModelEngine(metadata: metadata);
    final stagingDir = Directory(stagingDirPath);
    if (!stagingDir.existsSync()) stagingDir.createSync(recursive: true);

    final uuidTag = (uuid.length >= 6 ? uuid.substring(0, 6) : uuid.padRight(6, '0')).toUpperCase();
    final sessionPrefix = '${DateTime.now().millisecondsSinceEpoch}_${uuidTag.toLowerCase()}';
    final longSide = math.max(originalImage.width, originalImage.height);
    final img.Image annotatedImage = longSide > 1600
        ? img.copyResize(
            originalImage,
            width: originalImage.width >= originalImage.height ? 1600 : (originalImage.width * 1600 / longSide).round(),
            height: originalImage.height > originalImage.width ? 1600 : (originalImage.height * 1600 / longSide).round(),
            interpolation: img.Interpolation.linear,
          )
        : img.Image.from(originalImage);

    final jointsList = <InspectionJointModel>[];
    int passCount = 0;
    int failCount = 0;
    int uncertainCount = 0;
    int filteredNonSolderCount = 0;

    final int limit = math.min(jointBoxes.length, AppConstants.maxJointsPerScan);
    int jointIndex = 0;

    for (int i = 0; i < limit; i++) {
      final box = jointBoxes[i];
      final bool isManual = manualBoxFlags != null && i < manualBoxFlags.length && manualBoxFlags[i];

      final cropPatch = _cropWithContext(originalImage, box, padRatio: 1.0);
      final prediction = activeEngine.predict(cropPatch, confidenceThreshold, boardType: boardType);

      if (!isManual && !prediction.isSolderJoint) {
        filteredNonSolderCount++;
        onProgress?.call(i + 1, math.max(1, limit));
        continue;
      }

      jointIndex++;
      final cropPath = p.join(stagingDirPath, 'joint_${sessionPrefix}_$jointIndex.jpg');
      File(cropPath).writeAsBytesSync(img.encodeJpg(cropPatch, quality: 85));

      String finalResult = prediction.result;
      int? finalDefectId = prediction.defectTypeId;
      if (!prediction.isSolderJoint && isManual) {
        finalResult = AppConstants.statusUncertain;
        finalDefectId = null;
      }

      if (finalResult == AppConstants.statusPass) {
        passCount++;
      } else if (finalResult == AppConstants.statusFail) {
        failCount++;
      } else {
        uncertainCount++;
      }

      DefectTypeModel? matchedDefect;
      if (finalDefectId != null) {
        matchedDefect = defectTypes.cast<DefectTypeModel?>().firstWhere(
              (d) => d?.id == finalDefectId,
              orElse: () => null,
            );
      }

      jointsList.add(
        InspectionJointModel(
          jointIndex: jointIndex,
          bbox: box,
          result: finalResult,
          defectTypeId: finalDefectId,
          defectType: matchedDefect,
          confidence: prediction.confidence,
          cropImagePath: cropPath,
        ),
      );

      _drawAnnotationBox(
        annotatedImage,
        box,
        jointIndex,
        finalResult,
      );

      onProgress?.call(i + 1, math.max(1, limit));
    }

    final annotatedImagePath = p.join(stagingDirPath, 'pcb_result_$sessionPrefix.jpg');
    File(annotatedImagePath).writeAsBytesSync(img.encodeJpg(annotatedImage, quality: 85));

    String overallResult = AppConstants.statusPass;
    if (failCount > 0) {
      overallResult = AppConstants.statusFail;
    } else if (uncertainCount > 0 || jointsList.isEmpty) {
      overallResult = AppConstants.statusUncertain;
    }

    final String? notesText = filteredNonSolderCount > 0
        ? (locale == 'id'
            ? 'Soldy AI menyaring $filteredNonSolderCount objek non-solder / kaki komponen utuh.'
            : 'Soldy AI filtered $filteredNonSolderCount non-solder / uncut component lead object(s).')
        : null;

    stopwatch.stop();
    final inspectionCode = 'SL-$dateTag-$uuidTag';

    final inspection = InspectionModel(
      inspectionCode: inspectionCode,
      inspectedAt: nowIso,
      boardType: boardType,
      totalJoints: jointsList.length,
      passCount: passCount,
      failCount: failCount,
      uncertainCount: uncertainCount,
      overallResult: overallResult,
      imagePath: annotatedImagePath,
      modelVersion: metadata.modelName,
      totalInferenceTimeMs: stopwatch.elapsedMilliseconds,
      imageQualityStatus: qualityCheck.status,
      manualReviewStatus: false,
      isRework: isRework,
      parentInspectionId: parentInspectionId,
      notes: notesText,
      joints: jointsList,
    );

    return MultiSolderInferenceResult(
      isQualityPass: true,
      qualityStatusCode: qualityCheck.statusCode,
      qualityMessage: qualityCheck.message,
      inspection: inspection,
      annotatedImagePath: annotatedImagePath,
      totalLatencyMs: stopwatch.elapsedMilliseconds,
      filteredNonSolderCount: filteredNonSolderCount,
    );
  }

  static img.Image _cropWithContext(img.Image src, NormalizedBoundingBox box, {double padRatio = 1.25}) {
    if (src.width <= 0 || src.height <= 0) {
      return img.Image(width: 1, height: 1);
    }
    final safeBox = NormalizedBoundingBox(
      x: box.x.isFinite ? box.x.clamp(0.0, 1.0) : 0.0,
      y: box.y.isFinite ? box.y.clamp(0.0, 1.0) : 0.0,
      width: box.width.isFinite ? box.width.clamp(0.0, 1.0) : 0.0,
      height: box.height.isFinite ? box.height.clamp(0.0, 1.0) : 0.0,
    );
    final rect = safeBox.toPixelRect(Size(src.width.toDouble(), src.height.toDouble()));
    final int minPw = math.min(16, src.width);
    final int minPh = math.min(16, src.height);
    final int pw = (rect.width * padRatio).round().clamp(minPw, src.width);
    final int ph = (rect.height * padRatio).round().clamp(minPh, src.height);
    final int x = (rect.left + rect.width * 0.5 - pw * 0.5).round().clamp(0, math.max(0, src.width - pw));
    final int y = (rect.top + rect.height * 0.5 - ph * 0.5).round().clamp(0, math.max(0, src.height - ph));
    return img.copyCrop(src, x: x, y: y, width: pw, height: ph);
  }

  static void _drawAnnotationBox(
    img.Image image,
    NormalizedBoundingBox box,
    int index,
    String status,
  ) {
    if (image.width <= 0 || image.height <= 0) return;
    final rect = box.toPixelRect(Size(image.width.toDouble(), image.height.toDouble()));
    final int x = rect.left.round();
    final int y = rect.top.round();
    final int w = rect.width.round();
    final int h = rect.height.round();

    final img.ColorRgb8 color = status == AppConstants.statusPass
        ? img.ColorRgb8(22, 163, 74)
        : (status == AppConstants.statusFail ? img.ColorRgb8(220, 38, 38) : img.ColorRgb8(217, 119, 6));

    for (int t = 0; t < 3; t++) {
      final int x0 = (x - t).clamp(0, image.width - 1);
      final int y0 = (y - t).clamp(0, image.height - 1);
      final int x2 = (x + w + t).clamp(0, image.width - 1);
      final int y2 = (y + h + t).clamp(0, image.height - 1);
      img.drawRect(image, x1: x0, y1: y0, x2: x2, y2: y2, color: color);
    }
  }
}
