import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bounding_box.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../providers/inspection_providers.dart';
import 'inspection_result_screen.dart';

/// Layar Konfirmasi & Kalibrasi Titik Sambungan Solder (Interactive Joint Calibration)
class JointReviewScreen extends ConsumerStatefulWidget {
  final String imagePath;
  final List<NormalizedBoundingBox> initialBoxes;
  final bool isRework;
  final int? parentInspectionId;
  final String boardType;

  const JointReviewScreen({
    super.key,
    required this.imagePath,
    required this.initialBoxes,
    this.isRework = false,
    this.parentInspectionId,
    this.boardType = AppConstants.boardGeneralPcb,
  });

  @override
  ConsumerState<JointReviewScreen> createState() => _JointReviewScreenState();
}

class _JointReviewScreenState extends ConsumerState<JointReviewScreen> {
  late List<NormalizedBoundingBox> _boxes;
  late List<bool> _manualFlags;
  bool _isProcessingAI = false;
  int _analyzedCount = 0;
  int _totalAnalyzeCount = 0;

  Size? _imageSize;
  bool _imageLoadError = false;
  FileImage? _imageProvider;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  @override
  void initState() {
    super.initState();
    _boxes = List.from(widget.initialBoxes);
    _manualFlags = List<bool>.filled(widget.initialBoxes.length, false, growable: true);
    _resolveImageDimensions();
  }

  @override
  void didUpdateWidget(covariant JointReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final boxesChanged = !listEquals(oldWidget.initialBoxes, widget.initialBoxes);
    if (oldWidget.imagePath != widget.imagePath) {
      _disposeImageStream();
      setState(() {
        _imageSize = null;
        _imageLoadError = false;
        _boxes = List.from(widget.initialBoxes);
        _manualFlags = List<bool>.filled(widget.initialBoxes.length, false, growable: true);
      });
      _resolveImageDimensions();
    } else if (boxesChanged) {
      setState(() {
        _boxes = List.from(widget.initialBoxes);
        _manualFlags = List<bool>.filled(widget.initialBoxes.length, false, growable: true);
      });
    }
  }

  @override
  void dispose() {
    _disposeImageStream();
    super.dispose();
  }

  void _disposeImageStream() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _resolveImageDimensions() {
    _disposeImageStream();
    try {
      final file = File(widget.imagePath);
      if (!file.existsSync()) {
        _imageProvider = null;
        _imageLoadError = true;
        return;
      }
      final provider = FileImage(file);
      _imageProvider = provider;
      final stream = provider.resolve(const ImageConfiguration());
      final listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          if (mounted) {
            setState(() {
              _imageSize = Size(info.image.width.toDouble(), info.image.height.toDouble());
              _imageLoadError = false;
            });
          }
        },
        onError: (Object error, StackTrace? st) {
          developer.log('Gagal mendekode citra review: $error', name: 'JointReviewScreen', stackTrace: st);
          if (mounted) {
            setState(() {
              _imageLoadError = true;
            });
          }
        },
      );
      _imageStream = stream;
      _imageStreamListener = listener;
      stream.addListener(listener);
    } catch (e, st) {
      developer.log('Gagal membaca dimensi citra review: $e', name: 'JointReviewScreen', stackTrace: st);
      _imageLoadError = true;
    }
  }

  Rect _calculateFittedRect(BoxConstraints constraints) {
    if (_imageSize == null || _imageSize!.width <= 0 || _imageSize!.height <= 0) {
      return Rect.fromLTWH(0, 0, constraints.maxWidth, constraints.maxHeight);
    }
    final double imgAspect = _imageSize!.width / _imageSize!.height;
    final double containerAspect = constraints.maxWidth / constraints.maxHeight;

    double fittedWidth;
    double fittedHeight;
    double offsetX;
    double offsetY;

    if (containerAspect > imgAspect) {
      fittedHeight = constraints.maxHeight;
      fittedWidth = constraints.maxHeight * imgAspect;
      offsetX = (constraints.maxWidth - fittedWidth) / 2.0;
      offsetY = 0.0;
    } else {
      fittedWidth = constraints.maxWidth;
      fittedHeight = constraints.maxWidth / imgAspect;
      offsetX = 0.0;
      offsetY = (constraints.maxHeight - fittedHeight) / 2.0;
    }

    return Rect.fromLTWH(offsetX, offsetY, fittedWidth, fittedHeight);
  }

  void _handleImageTap(TapUpDetails details, BoxConstraints constraints) {
    if (_isProcessingAI || _imageSize == null) return;

    final fittedRect = _calculateFittedRect(constraints);
    final localPos = details.localPosition;
    if (!fittedRect.contains(localPos)) return;

    final double clickXNorm = ((localPos.dx - fittedRect.left) / fittedRect.width).clamp(0.0, 1.0);
    final double clickYNorm = ((localPos.dy - fittedRect.top) / fittedRect.height).clamp(0.0, 1.0);

    int clickedIndex = -1;
    for (int i = 0; i < _boxes.length; i++) {
      final b = _boxes[i];
      if (clickXNorm >= b.x &&
          clickXNorm <= b.x + b.width &&
          clickYNorm >= b.y &&
          clickYNorm <= b.y + b.height) {
        clickedIndex = i;
        break;
      }
    }

    if (clickedIndex == -1 && _boxes.length >= AppConstants.maxJointsPerScan) {
      final isId = ref.read(localeProvider) == 'id';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isId
                ? 'Maksimal ${AppConstants.maxJointsPerScan} titik solder per pemindaian.'
                : 'Maximum of ${AppConstants.maxJointsPerScan} solder points per scan reached.',
          ),
          backgroundColor: AppTheme.slateBlue,
        ),
      );
      return;
    }

    setState(() {
      if (clickedIndex != -1) {
        _boxes.removeAt(clickedIndex);
        if (clickedIndex < _manualFlags.length) {
          _manualFlags.removeAt(clickedIndex);
        }
      } else {
        const double boxSize = 0.075;
        final double bx = (clickXNorm - boxSize / 2).clamp(0.0, 1.0 - boxSize);
        final double by = (clickYNorm - boxSize / 2).clamp(0.0, 1.0 - boxSize);

        _boxes.add(NormalizedBoundingBox(
          x: bx,
          y: by,
          width: boxSize,
          height: boxSize,
        ));
        _manualFlags.add(true);
      }
    });
  }

  Future<void> _showQualityWarningDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppTheme.failRed, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                ref.trRead('retakeNeeded'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.slateBlueDark),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.slateBlue, foregroundColor: Colors.white),
            child: Text(ref.trRead('ok')),
          ),
        ],
      ),
    );
  }

  Future<void> _runAIEvaluation() async {
    if (_isProcessingAI) return;
    final locale = ref.read(localeProvider);
    final isId = locale == 'id';

    if (_boxes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ref.trRead('addMinOneJoint')),
          backgroundColor: AppTheme.failRed,
        ),
      );
      return;
    }

    setState(() {
      _analyzedCount = 0;
      _totalAnalyzeCount = _boxes.length;
      _isProcessingAI = true;
    });

    try {
      final aiService = await ref.read(aiServiceProvider.future);
      final repo = ref.read(repositoryProvider);
      final confidence = await repo.getDoubleSetting('confidence_threshold', AppConstants.defaultConfidenceThreshold);
      final blur = await repo.getDoubleSetting('blur_threshold', AppConstants.defaultBlurThreshold);
      final file = File(widget.imagePath);
      final bytes = await file.readAsBytes();

      final result = await aiService.analyzeMultiJoints(
        imageBytes: bytes,
        originalImagePath: widget.imagePath,
        boardType: widget.boardType,
        boxes: _boxes,
        isRework: widget.isRework,
        parentInspectionId: widget.parentInspectionId,
        confidenceThreshold: confidence,
        blurThreshold: blur,
        manualBoxFlags: _manualFlags,
        locale: locale,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _analyzedCount = done;
            _totalAnalyzeCount = total;
          });
        },
      );

      if (!mounted) return;

      if (!result.isQualityPass || result.inspection == null) {
        setState(() {
          _isProcessingAI = false;
        });
        await _showQualityWarningDialog(result.qualityMessage);
        return;
      }

      Navigator.pushReplacement(
        context,
        SolderPageRoute(
          builder: (_) => InspectionResultScreen(result: result),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessingAI = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isId ? 'Kesalahan inferensi AI: $e' : 'AI inference error: $e'),
          backgroundColor: AppTheme.failRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final padUnit = isId ? 'Pad' : (_boxes.length == 1 ? 'Pad' : 'Pads');
    final pointUnit = isId ? 'Titik' : (_boxes.length == 1 ? 'Point' : 'Points');

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          '${ref.tr('confirmJointsTitle')} (${_boxes.length} $padUnit)',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: ref.tr('resetPoints'),
            onPressed: _isProcessingAI
                ? null
                : () {
                    setState(() {
                      _boxes = List.from(widget.initialBoxes);
                      _manualFlags = List<bool>.filled(widget.initialBoxes.length, false, growable: true);
                    });
                  },
          ),
        ],
      ),
      body: Column(
        children: [
          // Calibration Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFF1E293B),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                  child: Container(
                    key: ValueKey(_boxes.length),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.softSky,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${_boxes.length} ${isId ? 'PAD' : (_boxes.length == 1 ? 'PAD' : 'PADS')}',
                      style: const TextStyle(
                        color: AppTheme.slateBlueDark,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    ref.tr('reviewBannerHint'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Interactive Image Area (BoxFit.contain)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final fittedRect = _calculateFittedRect(constraints);
                return GestureDetector(
                  onTapUp: (details) => _handleImageTap(details, constraints),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: Colors.black),
                      if (_imageLoadError || _imageProvider == null)
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 42),
                              const SizedBox(height: 10),
                              Text(
                                ref.tr('imageLoadFailed'),
                                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      else
                        Center(
                          child: Image(
                            image: _imageProvider!,
                            fit: BoxFit.contain,
                          ),
                        ),
                      if (_imageSize == null && !_imageLoadError)
                        const Center(
                          child: CircularProgressIndicator(color: AppTheme.softSky),
                        ),
                      if (_imageSize != null)
                        CustomPaint(
                          painter: _ReviewJointPainter(
                            boxes: List<NormalizedBoundingBox>.unmodifiable(_boxes),
                            fittedRect: fittedRect,
                          ),
                        ),
                      if (_isProcessingAI)
                        Positioned.fill(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const ScanSweep(color: AppTheme.softSky),
                              Container(
                                color: Colors.black.withAlpha(185),
                                padding: const EdgeInsets.symmetric(horizontal: 32),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SoldyAvatarAnimated(
                                        size: 68,
                                        mood: SoldyMood.inspecting,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        ref.tr('soldyAnalyzingTitle'),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: LinearProgressIndicator(
                                          value: _totalAnalyzeCount > 0 ? _analyzedCount / _totalAnalyzeCount : null,
                                          minHeight: 6,
                                          backgroundColor: Colors.white24,
                                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.softSky),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '$_analyzedCount / $_totalAnalyzeCount ${ref.tr('pointsCompleted')}',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),

          // Action Button
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.softSkyBorder, width: 1)),
            ),
            child: SafeArea(
              top: false,
              child: PressableScale(
                onTap: _isProcessingAI ? null : _runAIEvaluation,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: double.infinity,
                  height: 50,
                  decoration: BoxDecoration(
                    color: _isProcessingAI ? AppTheme.slateBlue.withValues(alpha: 0.5) : AppTheme.slateBlue,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${ref.tr('startQualityEval')} (${_boxes.length} $pointUnit) →',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewJointPainter extends CustomPainter {
  final List<NormalizedBoundingBox> boxes;
  final Rect fittedRect;

  _ReviewJointPainter({required this.boxes, required this.fittedRect});

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      final rect = Rect.fromLTWH(
        fittedRect.left + b.x * fittedRect.width,
        fittedRect.top + b.y * fittedRect.height,
        b.width * fittedRect.width,
        b.height * fittedRect.height,
      );

      final center = Offset(rect.center.dx, rect.center.dy);
      final radius = rect.width / 2;

      final ringPaint = Paint()
        ..color = const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, radius, ringPaint);

      final textSpan = TextSpan(
        text: '#${i + 1}',
        style: const TextStyle(
          color: Colors.black,
          fontSize: 9,
          fontWeight: FontWeight.w900,
        ),
      );
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();

      final double badgeWidth = textPainter.width + 6;
      const double badgeHeight = 13.0;
      final double maxLeft = math.max(fittedRect.left, fittedRect.right - badgeWidth);
      final double badgeLeft = rect.left.clamp(fittedRect.left, maxLeft);
      final double badgeTop = (rect.top - (badgeHeight + 1) >= fittedRect.top)
          ? rect.top - (badgeHeight + 1)
          : math.min(math.max(fittedRect.top, fittedRect.bottom - badgeHeight), rect.bottom + 2);

      final badgeRect = Rect.fromLTWH(badgeLeft, badgeTop, badgeWidth, badgeHeight);
      final bgPaint = Paint()..color = const Color(0xFF38BDF8);
      canvas.drawRect(badgeRect, bgPaint);
      textPainter.paint(canvas, Offset(badgeLeft + 3, badgeTop + 1));
    }
  }

  @override
  bool shouldRepaint(covariant _ReviewJointPainter oldDelegate) {
    return !listEquals(oldDelegate.boxes, boxes) || oldDelegate.fittedRect != fittedRect;
  }
}
