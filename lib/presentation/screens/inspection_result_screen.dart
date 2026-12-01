import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/animations/anim_kit.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/app_strings.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/defect_type_model.dart';
import '../../data/models/inspection_joint_model.dart';
import '../../data/models/inspection_model.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../features/shared/widgets/soldy_coach_banner.dart';
import '../../services/ai/ai_inference_service.dart';
import '../../services/export/export_service.dart';
import '../providers/inspection_providers.dart';
import '../widgets/status_chip.dart';
import 'camera_scan_screen.dart';

/// Layar Tampilan Hasil Analisis SolderLab
class InspectionResultScreen extends ConsumerStatefulWidget {
  final MultiSolderInferenceResult result;

  const InspectionResultScreen({
    super.key,
    required this.result,
  });

  @override
  ConsumerState<InspectionResultScreen> createState() => _InspectionResultScreenState();
}

class _InspectionResultScreenState extends ConsumerState<InspectionResultScreen> {
  bool _isSaving = false;
  bool _isSaved = false;
  InspectionModel? _currentInspection;

  @override
  void initState() {
    super.initState();
    _currentInspection = widget.result.inspection;
  }

  @override
  void dispose() {
    if (!_isSaved) {
      _cleanupUnsavedStagingFiles();
    }
    super.dispose();
  }

  void _cleanupUnsavedStagingFiles() {
    void deleteIfStaging(String? filePath, String prefix) {
      if (filePath == null || filePath.isEmpty) return;
      try {
        final dirName = p.basename(p.dirname(filePath));
        final name = p.basename(filePath);
        if (dirName == 'qc_staging' && name.startsWith(prefix)) {
          final f = File(filePath);
          if (f.existsSync()) f.deleteSync();
        }
      } catch (e, st) {
        developer.log('Pembersihan hasil staging gagal ($filePath): $e',
            name: 'InspectionResultScreen', stackTrace: st);
      }
    }

    deleteIfStaging(widget.result.annotatedImagePath, 'pcb_result_');
    for (final j in widget.result.inspection?.joints ?? const []) {
      deleteIfStaging(j.cropImagePath, 'joint_');
    }
  }

  Future<void> _saveToDatabase() async {
    if (_currentInspection == null || _isSaved) return;

    setState(() {
      _isSaving = true;
    });

    try {
      final repo = ref.read(repositoryProvider);
      final id = await repo.saveInspection(_currentInspection!);
      _currentInspection = _currentInspection!.copyWith(id: id);

      ref.invalidate(statisticsProvider);
      ref.invalidate(inspectionsListProvider);
      ref.invalidate(yieldTrendProvider);

      setState(() {
        _isSaved = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.tr('saveSuccessSnack')),
            backgroundColor: AppTheme.slateBlue,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${ref.tr('saveFailSnack')}: $e'),
            backgroundColor: AppTheme.failRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  static const List<DefectTypeModel> _fallbackDefectTypes = [
    DefectTypeModel(id: 1, defectCode: 'PASS_NORMAL', defectName: 'Normal Solder Joint', description: 'Ideal concave meniscus', category: 'CONFORMANCE', qualityStatus: 'PASS'),
    DefectTypeModel(id: 2, defectCode: 'D1_BRIDGE', defectName: 'Solder Bridging', description: 'Short circuit across pads', category: 'VOLUME', qualityStatus: 'FAIL'),
    DefectTypeModel(id: 3, defectCode: 'D2_COLD', defectName: 'Cold / Disturbed Solder', description: 'Dull or fractured surface', category: 'THERMAL', qualityStatus: 'FAIL'),
    DefectTypeModel(id: 4, defectCode: 'D3_INSUFFICIENT', defectName: 'Insufficient Wetting / Solder', description: 'Starved solder wetting', category: 'WETTING', qualityStatus: 'FAIL'),
    DefectTypeModel(id: 5, defectCode: 'D4_EXCESS', defectName: 'Excess Solder', description: 'Excessive bulbous tin', category: 'VOLUME', qualityStatus: 'FAIL'),
    DefectTypeModel(id: 6, defectCode: 'D5_PINHOLE', defectName: 'Pin Holes / Blow Holes', description: 'Microscopic gas void', category: 'THERMAL', qualityStatus: 'FAIL'),
  ];

  Future<void> _overrideJointStatus(int jointListIndex) async {
    final insp = _currentInspection;
    if (insp == null) return;
    final locale = ref.read(localeProvider);
    final isId = locale == 'id';
    final joint = insp.joints[jointListIndex];
    final defectTypes = ref.read(defectTypesProvider).value ?? _fallbackDefectTypes;

    final selected = await showModalBottomSheet<DefectTypeModel>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final currentLabel = joint.defectType?.defectCode != null
            ? AppStrings.defectName(joint.defectType!.defectCode, locale, fallback: joint.defectType!.defectName)
            : joint.result;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isId
                      ? 'Koreksi Manual • Kaki #${joint.jointIndex}'
                      : 'Manual Override • Joint #${joint.jointIndex}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.slateBlueDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isId
                      ? 'Prediksi AI: $currentLabel (${(joint.confidence * 100).toStringAsFixed(0)}%)'
                      : 'AI Prediction: $currentLabel (${(joint.confidence * 100).toStringAsFixed(0)}%)',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                ...defectTypes.map((dt) {
                  final isPassOption = dt.isPass;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isPassOption ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded,
                      color: isPassOption ? AppTheme.passGreen : AppTheme.failRed,
                    ),
                    title: Text(
                      AppStrings.defectName(dt.defectCode, locale, fallback: dt.defectName),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                    ),
                    subtitle: Text(
                      dt.defectCode,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                    ),
                    onTap: () => Navigator.pop(ctx, dt),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;

    final updatedJoints = List<InspectionJointModel>.from(insp.joints);
    updatedJoints[jointListIndex] = joint.copyWith(
      result: selected.isPass ? AppConstants.statusPass : AppConstants.statusFail,
      defectTypeId: selected.id,
      defectType: selected,
      confidence: 1.0,
    );

    int passCount = 0;
    int failCount = 0;
    int uncertainCount = 0;
    for (final j in updatedJoints) {
      if (j.isPass) {
        passCount++;
      } else if (j.isFail) {
        failCount++;
      } else {
        uncertainCount++;
      }
    }

    String overall = AppConstants.statusPass;
    if (failCount > 0) {
      overall = AppConstants.statusFail;
    } else if (uncertainCount > 0 || updatedJoints.isEmpty) {
      overall = AppConstants.statusUncertain;
    }

    final updatedInspection = insp.copyWith(
      passCount: passCount,
      failCount: failCount,
      uncertainCount: uncertainCount,
      overallResult: overall,
      manualReviewStatus: true,
      joints: updatedJoints,
    );

    setState(() {
      _currentInspection = updatedInspection;
    });

    if (_isSaved && updatedInspection.id != null) {
      await ref.read(repositoryProvider).updateInspectionReview(updatedInspection);
      ref.invalidate(statisticsProvider);
      ref.invalidate(inspectionsListProvider);
      ref.invalidate(yieldTrendProvider);
    }
  }

  Future<void> _exportPdf() async {
    if (_currentInspection == null) return;
    final locale = ref.read(localeProvider);
    try {
      final path = await ExportService.exportInspectionToPdf(_currentInspection!, locale: locale);
      final shared = await ExportService.shareExportFile(
        path,
        mimeType: 'application/pdf',
        title: ref.tr('sharePdfTitle'),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(shared ? ref.tr('openingPdfShare') : '${ref.tr('pdfCreated')}: $path'),
            backgroundColor: AppTheme.slateBlue,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${ref.tr('exportFailed')}: $e')),
        );
      }
    }
  }

  Future<void> _handleRetakeOrRework() async {
    if (!_isSaved && _currentInspection != null) {
      await _saveToDatabase();
    }
    if (!mounted) return;
    final isFail = !(_currentInspection?.isPass ?? true);
    Navigator.pushReplacement(
      context,
      SolderPageRoute(
        builder: (_) => CameraScanScreen(
          isRework: isFail,
          parentInspectionId: isFail ? _currentInspection?.id : null,
          boardType: _currentInspection?.boardType ?? AppConstants.boardGeneralPcb,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final insp = _currentInspection;
    if (insp == null) {
      return Scaffold(
        backgroundColor: AppTheme.warmEggshell,
        appBar: AppBar(
          backgroundColor: AppTheme.warmEggshell,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.slateBlue),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(ref.tr('inspectionResultTitle')),
        ),
        body: Center(child: Text(ref.tr('inspectionUnavailable'))),
      );
    }

    final isPass = insp.isPass;
    final isUncertain = insp.isUncertain;
    final Color bannerBg = isPass
        ? AppTheme.softSky
        : (isUncertain ? const Color(0xFFFFFBEB) : AppTheme.reworkBadgeBg);
    final Color bannerBorder = isPass
        ? AppTheme.softSkyBorder
        : (isUncertain ? const Color(0xFFFDE68A) : AppTheme.reworkBadgeBorder);
    final Color bannerTitleColor = isPass
        ? AppTheme.slateBlueDark
        : (isUncertain ? const Color(0xFFB45309) : AppTheme.failRed);
    final String bannerHeadline = isPass
        ? ref.tr('passHeadline')
        : (isUncertain
            ? (isId
                ? 'Perlu Verifikasi Manual (${insp.uncertainCount} Titik)'
                : 'Manual Verification Needed (${insp.uncertainCount} Joints)')
            : (isId
                ? 'Terdapat ${insp.failCount} Titik Solder Perlu Rework'
                : '${insp.failCount} Solder Joint(s) Require Rework'));
    final String bannerBody = isPass
        ? (isId
            ? 'Seluruh ${insp.totalJoints} titik sambungan memenuhi kriteria visual meniskus ideal (< 90°).'
            : 'All ${insp.totalJoints} solder joints satisfy ideal concave meniscus criteria (< 90°).')
        : (isUncertain
            ? (isId
                ? '${insp.passCount} titik optimal • ${insp.uncertainCount} titik memiliki keyakinan rendah; ketuk kartu untuk konfirmasi manual.'
                : '${insp.passCount} optimal joints • ${insp.uncertainCount} low-confidence joint(s); tap a card to confirm manually.')
            : (isId
                ? '${insp.passCount} titik optimal • ${insp.failCount} titik perlu rework${insp.uncertainCount > 0 ? " • ${insp.uncertainCount} perlu tinjauan" : ""}.'
                : '${insp.passCount} optimal • ${insp.failCount} require rework${insp.uncertainCount > 0 ? " • ${insp.uncertainCount} need review" : ""}.'));

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      appBar: AppBar(
        backgroundColor: AppTheme.warmEggshell,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.slateBlue),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          ref.tr('inspectionResultTitle'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppTheme.slateBlueDark,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined, color: AppTheme.slateBlue),
            tooltip: ref.tr('exportPdfTooltip'),
            onPressed: _exportPdf,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                children: [
                  // 1. Header Banner Status
                  FadeSlideIn(
                    index: 0,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: bannerBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: bannerBorder,
                          width: 1.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1052738D),
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '#${insp.inspectionCode} • ${insp.boardNameFor(locale)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.slateBlue,
                                    letterSpacing: 0.6,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              PopIn(
                                child: StatusChip(
                                  status: insp.overallStatus,
                                  useIndonesian: isId,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            bannerHeadline,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: bannerTitleColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            bannerBody,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textPrimary,
                              height: 1.35,
                            ),
                          ),
                          if (widget.result.filteredNonSolderCount > 0) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.softSkyBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.filter_alt_outlined, size: 14, color: AppTheme.slateBlue),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      isId
                                          ? 'Soldy AI menyaring ${widget.result.filteredNonSolderCount} kaki komponen utuh / non-solder'
                                          : 'Soldy AI filtered ${widget.result.filteredNonSolderCount} uncut lead / non-solder object(s)',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.slateBlueDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Soldy AI Coach Banner
                  FadeSlideIn(
                    index: 1,
                    child: SoldyCoachBanner(
                      mood: isPass
                          ? SoldyMood.happy
                          : (isUncertain ? SoldyMood.warning : SoldyMood.alert),
                      badge: ref.tr('soldyAnalysisBadge'),
                      locale: locale,
                      messages: isPass
                          ? (isId
                              ? [
                                  'Mantap! Seluruh ${insp.totalJoints} sambungan timah tampak bersih, cekung, dan menempel kuat di pad PCB.',
                                  'Kamu tetap dapat mengetuk kartu kaki di bawah jika ingin mengoreksi atau menyimpan log inspeksi.',
                                ]
                              : [
                                  'Great work! All ${insp.totalJoints} solder joints show clean concave fillets with full pad wetting.',
                                  'Tap any joint card below to verify details or save this session to your offline log.',
                                ])
                          : (isId
                              ? [
                                  'Soldy menemukan ${insp.failCount} titik perlu diperbaiki. Ketuk kartu titik mana pun untuk melihat atau koreksi status manual.',
                                  'Setelah merapikan solder dengan flux/wick, bersihkan sisa flux dengan IPA lalu gunakan tombol Scan Rework.',
                                ]
                              : [
                                  'Soldy flagged ${insp.failCount} joint(s) for rework. Tap any joint card below to inspect or override manually.',
                                  'After reworking with flux and wick, clean residual flux with IPA and tap Rework Scan.',
                                ]),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 2. Three Metric Cards
                  FadeSlideIn(
                    index: 1,
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildMetricBox(
                            title: ref.tr('totalPointsBox'),
                            numericValue: insp.totalJoints,
                            subtitle: ref.tr('padsInspectedSub'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMetricBox(
                            title: ref.tr('optimalBox'),
                            numericValue: insp.passCount,
                            subtitle: isId
                                ? '${insp.yieldRate.toStringAsFixed(0)}% Sesuai'
                                : '${insp.yieldRate.toStringAsFixed(0)}% Pass',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMetricBox(
                            title: ref.tr('reworkBox'),
                            numericValue: insp.failCount,
                            subtitle: insp.failCount > 0
                                ? ref.tr('needsFixSub')
                                : ref.tr('zeroDefectsSub'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 3. Annotated PCB Evidence Photo
                  if (insp.imagePath.isNotEmpty && File(insp.imagePath).existsSync()) ...[
                    FadeSlideIn(
                      index: 2,
                      child: PressableScale(
                        onTap: () => _openFullImageDialog(context, insp.imagePath),
                        child: Container(
                          width: double.infinity,
                          height: 180,
                          decoration: AppTheme.cardDecoration(),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.file(
                                File(insp.imagePath),
                                fit: BoxFit.cover,
                              ),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.zoom_in_rounded, color: Colors.white, size: 14),
                                      const SizedBox(width: 4),
                                      Text(
                                        ref.tr('zoom'),
                                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 4. Joint Breakdown List
                  Text(
                    insp.failCount > 0
                        ? ref.tr('reworkSectionTitle')
                        : ref.tr('allJointsSectionTitle'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlue,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 10),

                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: insp.joints.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final joint = insp.joints[index];
                      return FadeSlideIn(
                        index: 3 + (index % 8),
                        child: _buildJointCard(joint, index, locale),
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // 5. Re-Verification Procedure
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.cardDecoration(
                      backgroundColor: Colors.white,
                      borderColor: AppTheme.softSkyBorder,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline_rounded, color: AppTheme.slateBlue, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ref.tr('reverifyTitle'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.slateBlue,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                ref.tr('reverifyBody'),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textPrimary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),

            // Bottom Action Dock (clean 1-line buttons)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppTheme.softSkyBorder, width: 1)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: _handleRetakeOrRework,
                        icon: Icon(isPass ? Icons.add_a_photo_outlined : Icons.build_circle_outlined, size: 18),
                        label: Text(
                          isPass ? ref.tr('scanOtherBoard') : ref.tr('reworkRescanBtn'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isPass ? AppTheme.slateBlue : AppTheme.failRed,
                          side: BorderSide(color: isPass ? AppTheme.softSkyBorder : AppTheme.failRed, width: 1.5),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: (_isSaved || _isSaving) ? null : _saveToDatabase,
                        icon: _isSaving
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : _isSaved
                                ? const PopIn(child: Icon(Icons.check_circle_rounded, size: 18))
                                : const Icon(Icons.save_rounded, size: 18),
                        label: Text(
                          _isSaving
                              ? ref.tr('saving')
                              : (_isSaved ? ref.tr('saved') : ref.tr('saveToLog')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.slateBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openFullImageDialog(BuildContext context, String imagePath) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Image.file(File(imagePath), fit: BoxFit.contain),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricBox({required String title, required int numericValue, required String subtitle}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textMuted,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          CountUpText(
            value: numericValue.toDouble(),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: AppTheme.slateBlueDark,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJointCard(InspectionJointModel joint, int index, String locale) {
    final bool isId = locale == 'id';
    final isJointPass = joint.isPass;
    final isJointUncertain = joint.isUncertain;
    final Color cardBorder = isJointPass
        ? AppTheme.softSkyBorder
        : (isJointUncertain ? const Color(0xFFFDE68A) : AppTheme.reworkBadgeBorder);
    final Color iconBg = isJointPass
        ? AppTheme.softSky
        : (isJointUncertain ? const Color(0xFFFEF3C7) : AppTheme.reworkBadgeBg);
    final Color iconColor = isJointPass
        ? AppTheme.slateBlue
        : (isJointUncertain ? const Color(0xFFB45309) : AppTheme.failRed);
    final IconData iconData = isJointPass
        ? Icons.check_circle_outline_rounded
        : (isJointUncertain ? Icons.help_outline_rounded : Icons.build_circle_outlined);

    final defectLabel = joint.defectType?.defectCode != null
        ? AppStrings.defectName(joint.defectType!.defectCode, locale, fallback: joint.defectType!.defectName)
        : (isJointPass
            ? (isId ? 'Meniskus Cekung Ideal (< 90°)' : 'Ideal Concave Meniscus (< 90°)')
            : (isJointUncertain
                ? (isId ? 'Perlu Verifikasi Operator' : 'Operator Verification Needed')
                : (isId ? 'Perlu Rework' : 'Rework Required')));

    return InkWell(
      onTap: () => _overrideJointStatus(index),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.cardDecoration(
          backgroundColor: Colors.white,
          borderColor: cardBorder,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                iconData,
                color: iconColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isId
                              ? 'Kaki #${joint.jointIndex} • Pad Sambungan'
                              : 'Joint #${joint.jointIndex} • Solder Pad',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.slateBlueDark,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusChip(
                        status: joint.result,
                        fontSize: 10,
                        useIndonesian: isId,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          defectLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isJointPass ? AppTheme.textSecondary : iconColor,
                          ),
                        ),
                      ),
                      Text(
                        '${(joint.confidence * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isJointUncertain
                        ? (isId
                            ? 'Keyakinan AI di bawah ambang. Ketuk kartu ini untuk menetapkan status manual.'
                            : 'AI confidence below threshold. Tap this card to set status manually.')
                        : AppStrings.reworkAdvice(joint.defectCode, isJointPass, locale),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textPrimary,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ref.tr('tapToOverride'),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.slateBlue,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
