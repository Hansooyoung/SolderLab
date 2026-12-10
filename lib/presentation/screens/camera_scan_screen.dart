import 'dart:developer' as developer;
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bounding_box.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../services/ai/ai_inference_service.dart';
import '../../services/ai/solder_localizer_service.dart';
import '../providers/inspection_providers.dart';
import '../widgets/bounding_box_overlay.dart';
import '../widgets/inspection_shared_widgets.dart';
import 'joint_review_screen.dart';
import 'permission_screen.dart';

/// Halaman Pemindaian Kamera Cerdas dengan Pre-Capture Environmental Diagnostics
class CameraScanScreen extends ConsumerStatefulWidget {
  final bool isRework;
  final int? parentInspectionId;
  final String boardType;
  final Future<List<CameraDescription>> Function()? availableCamerasLoader;
  final CameraController Function(
    CameraDescription description,
    ResolutionPreset preset, {
    bool enableAudio,
    ImageFormatGroup? imageFormatGroup,
  })? cameraControllerBuilder;

  const CameraScanScreen({
    super.key,
    this.isRework = false,
    this.parentInspectionId,
    this.boardType = AppConstants.boardGeneralPcb,
    this.availableCamerasLoader,
    this.cameraControllerBuilder,
  });

  @override
  ConsumerState<CameraScanScreen> createState() => _CameraScanScreenState();
}

class _CameraScanScreenState extends ConsumerState<CameraScanScreen> with WidgetsBindingObserver {
  CameraController? _cameraController;
  List<CameraDescription> _availableCameras = [];
  bool _isCameraInitialized = false;
  bool _isProcessing = false;
  bool _isFlashOn = false;
  double _currentZoomLevel = 1.0;
  double _maxZoomLevel = 5.0;

  bool _isMultiJointMode = true;
  String _lightStatus = 'OPTIMAL'; // 'OPTIMAL', 'DARK', 'GLARE'
  String _focusStatus = 'SHARP'; // 'SHARP', 'BLUR'
  int _detectedJointsCount = 0;

  List<NormalizedBoundingBox> _activeBoxes = [];
  bool _isProcessingLiveFrame = false;
  bool _isCameraTransitioning = false;
  Future<void>? _activeDisposal;
  DateTime _lastFrameTime = DateTime.now();
  int _sensorOrientation = 90;
  AIInferenceService? _aiService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeCameraSync();
    super.dispose();
  }

  void _disposeCameraSync() {
    final ctrl = _cameraController;
    _cameraController = null;
    if (ctrl == null) return;
    if (ctrl.value.isInitialized && ctrl.value.isStreamingImages) {
      ctrl.stopImageStream().catchError((Object e, StackTrace st) {
        developer.log('Stop stream saat dispose gagal: $e', name: 'CameraScanScreen', stackTrace: st);
      }).whenComplete(() {
        ctrl.dispose().catchError((Object e, StackTrace st) {
          developer.log('Dispose kamera saat unmount gagal: $e', name: 'CameraScanScreen', stackTrace: st);
        });
      });
    } else {
      ctrl.dispose().catchError((Object e, StackTrace st) {
        developer.log('Dispose kamera saat unmount gagal: $e', name: 'CameraScanScreen', stackTrace: st);
      });
    }
  }

  Future<void> _disposeCamera() {
    final existing = _activeDisposal;
    if (existing != null) return existing;
    final ctrl = _cameraController;
    _cameraController = null;
    if (mounted) {
      setState(() {
        _isCameraInitialized = false;
      });
    }
    if (ctrl == null) return Future<void>.value();
    final Future<void> op = () async {
      try {
        if (ctrl.value.isInitialized && ctrl.value.isStreamingImages) {
          await ctrl.stopImageStream();
        }
      } catch (e, st) {
        developer.log('Stop stream gagal: $e', name: 'CameraScanScreen', stackTrace: st);
      }
      try {
        await ctrl.dispose();
      } catch (e, st) {
        developer.log('Dispose kamera gagal: $e', name: 'CameraScanScreen', stackTrace: st);
      }
    }();
    late final Future<void> tracked;
    tracked = op.whenComplete(() {
      if (identical(_activeDisposal, tracked)) _activeDisposal = null;
    });
    _activeDisposal = tracked;
    return tracked;
  }

  Future<void> _cleanupTempFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (e, st) {
      developer.log('Pembersihan berkas staging dilewati ($path): $e', name: 'CameraScanScreen', stackTrace: st);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      final isCurrentRoute = mounted && (ModalRoute.of(context)?.isCurrent ?? true);
      if (isCurrentRoute && !_isProcessing && (_cameraController == null || !_isCameraInitialized)) {
        _initCamera();
      }
    }
  }

  Future<void> _initCamera() async {
    if (_isCameraTransitioning) return;
    _isCameraTransitioning = true;
    CameraController? pendingCtrl;
    try {
      await _activeDisposal;
      final granted = await PermissionScreen.isCameraAccessReady(ref.read(repositoryProvider));

      if (!granted && mounted) {
        final ok = await Navigator.push<bool>(
          context,
          SolderPageRoute(builder: (_) => const PermissionScreen(returnResultOnGrant: true)),
        );
        if (ok != true) {
          if (mounted) Navigator.pop(context);
          return;
        }
      }

      if (!mounted) return;
      _aiService ??= await ref.read(aiServiceProvider.future);
      _availableCameras = await (widget.availableCamerasLoader ?? availableCameras)();
      if (_availableCameras.isEmpty) {
        if (mounted) {
          _showErrorDialog(ref.trRead('cameraNotFoundTitle'), ref.trRead('cameraNotFoundMsg'));
        }
        return;
      }

      final backCamera = _availableCameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.back,
        orElse: () => _availableCameras.first,
      );
      _sensorOrientation = backCamera.sensorOrientation;

      final formatGroup = Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888;
      final ctrl = widget.cameraControllerBuilder != null
          ? widget.cameraControllerBuilder!(
              backCamera,
              ResolutionPreset.high,
              enableAudio: false,
              imageFormatGroup: formatGroup,
            )
          : CameraController(
              backCamera,
              ResolutionPreset.high,
              enableAudio: false,
              imageFormatGroup: formatGroup,
            );
      pendingCtrl = ctrl;

      await ctrl.initialize();
      final lifecycleState = WidgetsBinding.instance.lifecycleState;
      final isBackgrounded = lifecycleState == AppLifecycleState.inactive ||
          lifecycleState == AppLifecycleState.paused ||
          lifecycleState == AppLifecycleState.detached;
      if (!mounted || isBackgrounded) {
        await ctrl.dispose();
        pendingCtrl = null;
        return;
      }
      _cameraController = ctrl;
      pendingCtrl = null;

      try {
        await ctrl.setFocusMode(FocusMode.auto);
        _maxZoomLevel = await ctrl.getMaxZoomLevel();
        await ctrl.setFlashMode(FlashMode.off);
        _isFlashOn = false;
      } catch (_) {}

      _setupDefaultBoxes();
      _startLiveStreamDetection();

      if (mounted) {
        setState(() {
          _isCameraInitialized = true;
        });
      }
    } catch (e) {
      if (pendingCtrl != null) {
        try {
          await pendingCtrl.dispose();
        } catch (_) {}
      }
      if (mounted) {
        _showErrorDialog(ref.trRead('cameraInitFailedTitle'), '$e');
      }
    } finally {
      _isCameraTransitioning = false;
    }
  }

  void _startLiveStreamDetection() {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (controller.value.isStreamingImages) return;
      controller.startImageStream((CameraImage image) {
        if (!mounted || _isProcessing) return;
        final now = DateTime.now();
        if (_isProcessingLiveFrame || now.difference(_lastFrameTime).inMilliseconds < 250) {
          return;
        }
        if (image.planes.isEmpty) return;

        _isProcessingLiveFrame = true;
        _lastFrameTime = now;

        // Salin byte plane secara sinkron sebelum callback CameraX me-recycle buffer
        final yPlane = image.planes[0];
        final uPlane = image.planes.length > 1 ? image.planes[1] : null;
        final vPlane = image.planes.length > 2 ? image.planes[2] : null;

        final yBytes = Uint8List.fromList(yPlane.bytes);
        final uBytes = uPlane != null ? Uint8List.fromList(uPlane.bytes) : null;
        final vBytes = vPlane != null ? Uint8List.fromList(vPlane.bytes) : null;
        final width = image.width;
        final height = image.height;
        final yStride = yPlane.bytesPerRow;
        final uvStride = uPlane?.bytesPerRow;
        final uvPixelStride = uPlane?.bytesPerPixel;
        final isBgra = image.format.group == ImageFormatGroup.bgra8888;
        final worker = _aiService?.worker;

        Future<LiveFrameAnalysis> futureAnalysis;
        if (worker != null) {
          futureAnalysis = worker.analyzeLiveFrame(
            yPlaneBytes: yBytes,
            width: width,
            height: height,
            bytesPerRow: yStride,
            uPlaneBytes: uBytes,
            vPlaneBytes: vBytes,
            uvBytesPerRow: uvStride,
            uvPixelStride: uvPixelStride,
            isBgra: isBgra,
            maxJoints: AppConstants.maxJointsLivePreview,
          );
        } else {
          futureAnalysis = Future.value(
            SolderLocalizerService.analyzeLiveCameraFrame(
              yPlaneBytes: yBytes,
              width: width,
              height: height,
              bytesPerRow: yStride,
              uPlaneBytes: uBytes,
              vPlaneBytes: vBytes,
              uvBytesPerRow: uvStride,
              uvPixelStride: uvPixelStride,
              isBgra: isBgra,
              maxJoints: AppConstants.maxJointsLivePreview,
              modelEngine: _aiService?.modelEngine,
            ),
          );
        }

        futureAnalysis.then((liveResult) {
          final displayBoxes = _isMultiJointMode
              ? SolderLocalizerService.rotateNormalizedBoxesForDisplay(
                  liveResult.boxes,
                  _sensorOrientation,
                )
              : null;
          if (mounted && !_isProcessing) {
            setState(() {
              if (displayBoxes != null) {
                _activeBoxes = displayBoxes;
                _detectedJointsCount = displayBoxes.length;
              }
              _lightStatus = liveResult.lightStatus;
              _focusStatus = liveResult.focusStatus;
            });
          }
        }).catchError((Object e, StackTrace st) {
          developer.log('Frame live dilewati: $e', name: 'CameraScanScreen', stackTrace: st);
        }).whenComplete(() {
          _isProcessingLiveFrame = false;
        });
      });
    } catch (e, st) {
      developer.log('Mulai stream kamera gagal: $e', name: 'CameraScanScreen', stackTrace: st);
    }
  }

  Future<void> _stopLiveStreamDetection() async {
    final controller = _cameraController;
    if (controller != null && controller.value.isInitialized && controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (e, st) {
        developer.log('Hentikan stream kamera gagal: $e', name: 'CameraScanScreen', stackTrace: st);
      }
    }
  }

  void _setupDefaultBoxes() {
    if (_isMultiJointMode) {
      _activeBoxes = [];
      _detectedJointsCount = 0;
    } else {
      _activeBoxes = const [
        NormalizedBoundingBox(x: 0.30, y: 0.35, width: 0.40, height: 0.30),
      ];
      _detectedJointsCount = 1;
    }
  }

  Future<void> _toggleFlash() async {
    final ctrl = _cameraController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final nextFlash = !_isFlashOn;
    try {
      await ctrl.setFlashMode(nextFlash ? FlashMode.torch : FlashMode.off);
      if (mounted) {
        setState(() {
          _isFlashOn = nextFlash;
        });
      }
    } catch (e, st) {
      developer.log('Ubah mode flash gagal: $e', name: 'CameraScanScreen', stackTrace: st);
    }
  }

  Future<void> _setZoom(double zoom) async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    try {
      final target = zoom.clamp(1.0, _maxZoomLevel);
      await _cameraController!.setZoomLevel(target);
      if (mounted) {
        setState(() {
          _currentZoomLevel = target;
        });
      }
    } catch (e, st) {
      developer.log('Ubah zoom kamera gagal: $e', name: 'CameraScanScreen', stackTrace: st);
    }
  }

  Future<CapturePrecheckResult> _runCapturePrecheck({
    required String capturePath,
    required String locale,
  }) async {
    final bytes = await File(capturePath).readAsBytes();
    final blurThreshold = await ref.read(repositoryProvider).getDoubleSetting(
          'blur_threshold',
          AppConstants.defaultBlurThreshold,
        );
    final appDir = await getApplicationDocumentsDirectory();
    final stagingDirPath = '${appDir.path}/qc_staging';
    final AIInferenceService aiService = _aiService ?? (await ref.read(aiServiceProvider.future));
    _aiService = aiService;

    return AIInferenceService.precheckAndDetectCapture(
      rawBytes: bytes,
      stagingDirPath: stagingDirPath,
      blurThreshold: blurThreshold,
      metadata: aiService.modelEngine.metadata,
      worker: aiService.worker,
      locale: locale,
    );
  }

  Future<void> _captureAndAnalyze() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized || _isProcessing) {
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    HapticFeedback.mediumImpact();
    String? rawCapturePath;
    String? optimizedStagingPath;
    bool navigatedToReview = false;
    CameraRescanRequest? rescanRequest;

    try {
      final locale = ref.read(localeProvider);
      await _stopLiveStreamDetection();

      final XFile photoFile = await _cameraController!.takePicture();
      rawCapturePath = photoFile.path;

      final precheck = await _runCapturePrecheck(
        capturePath: rawCapturePath,
        locale: locale,
      );
      optimizedStagingPath = precheck.optimizedImagePath;

      if (optimizedStagingPath != null && rawCapturePath != optimizedStagingPath) {
        await _cleanupTempFile(rawCapturePath);
        rawCapturePath = null;
      }

      if (!precheck.isQualityPass) {
        final statusCode = precheck.qualityStatusCode;
        final bool isTooDark = statusCode == 'TOO_DARK';
        final bool isBlurry = statusCode == 'BLURRY';
        final bool isGlare = statusCode == 'TOO_BRIGHT';

        if (mounted) {
          setState(() {
            _lightStatus = isTooDark ? 'DARK' : (isGlare ? 'GLARE' : 'OPTIMAL');
            _focusStatus = isBlurry ? 'BLUR' : 'SHARP';
          });
          await _showQualityWarningDialog(
            precheck.qualityMessage,
            isDark: isTooDark,
            isBlur: isBlurry,
            isNoSolder: false,
          );
        }
        _startLiveStreamDetection();
        return;
      }

      List<NormalizedBoundingBox> targetBoxes = _isMultiJointMode
          ? precheck.detectedBoxes
          : const [NormalizedBoundingBox(x: 0.30, y: 0.35, width: 0.40, height: 0.30)];

      if (targetBoxes.isEmpty) {
        if (mounted) {
          final isId = locale == 'id';
          final filteredMsg = precheck.filteredNonSolderCount > 0
              ? (isId
                  ? 'Soldy AI menyaring ${precheck.filteredNonSolderCount} kaki komponen / objek non-solder dan tidak menemukan titik timah yang siap periksa. Arahkan kamera lebih dekat ke sambungan timah pada PCB.'
                  : 'Soldy AI filtered ${precheck.filteredNonSolderCount} non-solder / uncut component lead(s) and found no solder pads ready to inspect. Move closer to the soldered pads.')
              : ref.trRead('statusNoSolder');
          await _showQualityWarningDialog(
            filteredMsg,
            isDark: false,
            isBlur: false,
            isNoSolder: true,
          );
        }
        _startLiveStreamDetection();
        return;
      }

      if (!mounted) return;
      setState(() {
        _detectedJointsCount = targetBoxes.length;
        _lightStatus = 'OPTIMAL';
        _focusStatus = 'SHARP';
      });

      // Dispose CameraController sebelum masuk ke JointReviewScreen agar bebas konflik CameraX saat loop rework
      await _disposeCamera();

      if (!mounted) return;
      navigatedToReview = true;
      rescanRequest = await Navigator.push<CameraRescanRequest>(
        context,
        SolderPageRoute(
          builder: (_) => JointReviewScreen(
            imagePath: optimizedStagingPath ?? rawCapturePath!,
            initialBoxes: targetBoxes,
            isRework: widget.isRework,
            parentInspectionId: widget.parentInspectionId,
            boardType: widget.boardType,
          ),
        ),
      );

      if (rescanRequest == null && mounted) {
        setState(() => _isProcessing = false);
        await _initCamera();
      }
    } catch (e) {
      if (mounted) {
        await _showErrorDialog(ref.trRead('analysisFailedTitle'), '$e');
        if (!mounted) return;
        if (navigatedToReview && _cameraController == null) {
          setState(() => _isProcessing = false);
          await _initCamera();
        } else {
          _startLiveStreamDetection();
        }
      }
    } finally {
      await _cleanupTempFile(rawCapturePath);
      await _cleanupTempFile(optimizedStagingPath);
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }

    if (rescanRequest != null && mounted) {
      final req = rescanRequest;
      Navigator.pushReplacement(
        context,
        SolderPageRoute(
          builder: (_) => CameraScanScreen(
            isRework: req.isRework,
            parentInspectionId: req.parentInspectionId,
            boardType: req.boardType,
          ),
        ),
      );
    }
  }

  Future<void> _showQualityWarningDialog(String message, {required bool isDark, required bool isBlur, required bool isNoSolder}) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkSurface,
        title: Row(
          children: [
            Icon(
              isDark ? Icons.brightness_low : (isBlur ? Icons.blur_on : Icons.warning_amber_rounded),
              color: AppTheme.uncertainYellow,
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                ref.trRead('retakeNeeded'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 13, height: 1.4),
            ),
            if (isDark) ...[
              const SizedBox(height: 12),
              Text(
                ref.trRead('adviceDark'),
                style: const TextStyle(color: AppTheme.accentBlue, fontSize: 11.5),
              ),
            ],
            if (isBlur) ...[
              const SizedBox(height: 12),
              Text(
                ref.trRead('adviceBlur'),
                style: const TextStyle(color: AppTheme.accentBlue, fontSize: 11.5),
              ),
            ],
            if (isNoSolder) ...[
              const SizedBox(height: 12),
              Text(
                ref.trRead('adviceNoSolder'),
                style: const TextStyle(color: AppTheme.accentBlue, fontSize: 11.5),
              ),
            ],
          ],
        ),
        actions: [
          if (isDark && !_isFlashOn)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _toggleFlash();
              },
              child: Text(
                ref.trRead('turnOnFlash'),
                style: const TextStyle(color: AppTheme.accentBlue, fontWeight: FontWeight.w700),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              ref.trRead('retakeButton'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showErrorDialog(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkSurface,
        title: Text(title, style: const TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.bold)),
        content: Text(message, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              ref.trRead('ok'),
              style: const TextStyle(color: AppTheme.accentBlue, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isId = ref.watch(localeProvider) == 'id';
    final lightLabel = _lightStatus == 'OPTIMAL'
        ? ref.tr('hudLightOk')
        : (_lightStatus == 'DARK' ? ref.tr('hudLightDark') : ref.tr('hudLightGlare'));
    final focusLabel = _focusStatus == 'SHARP' ? ref.tr('hudFocusSharp') : ref.tr('hudFocusBlur');

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isMultiJointMode ? ref.tr('multiJointMode') : ref.tr('singleMacroMode'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.isRework)
              Text(
                '${ref.tr('reworkBannerPrefix')}${widget.parentInspectionId ?? "-"}',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.orangeAccent),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_isFlashOn ? Icons.flash_on : Icons.flash_off),
            color: _isFlashOn ? Colors.yellow : Colors.white,
            tooltip: isId ? 'Lampu Kilat' : 'Flash',
            onPressed: _toggleFlash,
          ),
          IconButton(
            icon: Icon(_isMultiJointMode ? Icons.grid_view : Icons.crop_free),
            color: Colors.white,
            tooltip: _isMultiJointMode ? ref.tr('multiJointMode') : ref.tr('singleMacroMode'),
            onPressed: () {
              setState(() {
                _isMultiJointMode = !_isMultiJointMode;
                _setupDefaultBoxes();
              });
            },
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_isCameraInitialized && _cameraController != null)
            Builder(
              builder: (context) {
                final pvSize = _cameraController!.value.previewSize;
                final bool isLandscapeSensor = _sensorOrientation == 90 || _sensorOrientation == 270;
                final double displayAspect = (pvSize != null && pvSize.width > 0 && pvSize.height > 0)
                    ? (isLandscapeSensor ? (pvSize.height / pvSize.width) : (pvSize.width / pvSize.height))
                    : _cameraController!.value.aspectRatio;
                return Center(
                  child: AspectRatio(
                    aspectRatio: displayAspect,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(_cameraController!),
                        BoundingBoxOverlay(boxes: _activeBoxes),
                      ],
                    ),
                  ),
                );
              },
            )
          else
            const Center(child: CircularProgressIndicator(color: AppTheme.accentBlue)),

          // Top Pre-Capture Diagnostics HUD
          Positioned(
            top: 12,
            left: 14,
            right: 14,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(200),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.darkBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Flexible(
                        child: _buildStatusIndicator(
                          icon: Icons.light_mode,
                          label: lightLabel,
                          color: _lightStatus == 'OPTIMAL' ? AppTheme.passGreen : AppTheme.failRed,
                        ),
                      ),
                      Container(width: 1, height: 16, color: AppTheme.darkBorder, margin: const EdgeInsets.symmetric(horizontal: 4)),
                      Flexible(
                        child: _buildStatusIndicator(
                          icon: Icons.center_focus_strong,
                          label: focusLabel,
                          color: _focusStatus == 'SHARP' ? AppTheme.passGreen : AppTheme.uncertainYellow,
                        ),
                      ),
                      Container(width: 1, height: 16, color: AppTheme.darkBorder, margin: const EdgeInsets.symmetric(horizontal: 4)),
                      Flexible(
                        child: _buildStatusIndicator(
                          icon: Icons.grain,
                          label: '$_detectedJointsCount ${ref.tr('hudPadsSuffix')}',
                          color: AppTheme.accentBlue,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(160),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _isMultiJointMode ? ref.tr('multiInstruction') : ref.tr('macroInstruction'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),

          // Zoom Controls
          Positioned(
            right: 14,
            bottom: 120,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(180),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.darkBorder),
              ),
              child: Column(
                children: [
                  IconButton(
                    icon: const Icon(Icons.add, size: 18, color: Colors.white),
                    onPressed: () => _setZoom(_currentZoomLevel + 0.5),
                  ),
                  Text(
                    '${_currentZoomLevel.toStringAsFixed(1)}x',
                    style: const TextStyle(fontSize: 10, color: AppTheme.accentBlue, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove, size: 18, color: Colors.white),
                    onPressed: () => _setZoom(_currentZoomLevel - 0.5),
                  ),
                ],
              ),
            ),
          ),

          // Processing Overlay
          if (_isProcessing)
            Positioned.fill(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ScanSweep(color: AppTheme.accentBlue),
                  Container(
                    color: Colors.black.withAlpha(185),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SoldyAvatarAnimated(size: 72, mood: SoldyMood.inspecting),
                          const SizedBox(height: 12),
                          Text(
                            ref.tr('analyzingJoints'),
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Shutter Button
          Positioned(
            bottom: 28,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PressableScale(
                  onTap: _isProcessing ? null : _captureAndAnalyze,
                  pressedScale: 0.90,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                      color: _isProcessing ? Colors.grey : AppTheme.accentBlue,
                      boxShadow: _isProcessing
                          ? const []
                          : [
                              BoxShadow(
                                color: AppTheme.accentBlue.withValues(alpha: 0.4),
                                blurRadius: 16,
                                spreadRadius: 2,
                              ),
                            ],
                    ),
                    child: const Icon(
                      Icons.camera_alt,
                      color: Color(0xFF001E36),
                      size: 34,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator({required IconData icon, required String label, required Color color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}
