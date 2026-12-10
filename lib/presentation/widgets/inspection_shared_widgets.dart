import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/defect_type_model.dart';
import '../../data/models/inspection_joint_model.dart';

/// Directive returned when the user chooses to rescan or rework from a completed inspection.
class CameraRescanRequest {
  final bool isRework;
  final int? parentInspectionId;
  final String boardType;

  const CameraRescanRequest({
    required this.isRework,
    this.parentInspectionId,
    required this.boardType,
  });
}

/// Canonical defect type fallback matching SQLite v5 seed rows 1..6.
const List<DefectTypeModel> defaultFallbackDefectTypes = [
  DefectTypeModel(
    id: 1,
    defectCode: 'PASS_NORMAL',
    defectName: 'Normal Solder Joint',
    description: 'Ideal concave meniscus',
    category: 'CONFORMANCE',
    qualityStatus: 'PASS',
  ),
  DefectTypeModel(
    id: 2,
    defectCode: 'D1_BRIDGE',
    defectName: 'Solder Bridging',
    description: 'Short circuit across pads',
    category: 'VOLUME',
    qualityStatus: 'FAIL',
  ),
  DefectTypeModel(
    id: 3,
    defectCode: 'D2_COLD',
    defectName: 'Cold / Disturbed Solder',
    description: 'Dull or fractured surface',
    category: 'THERMAL',
    qualityStatus: 'FAIL',
  ),
  DefectTypeModel(
    id: 4,
    defectCode: 'D3_INSUFFICIENT',
    defectName: 'Insufficient Wetting / Solder',
    description: 'Starved solder wetting',
    category: 'WETTING',
    qualityStatus: 'FAIL',
  ),
  DefectTypeModel(
    id: 5,
    defectCode: 'D4_EXCESS',
    defectName: 'Excess Solder',
    description: 'Excessive bulbous tin',
    category: 'VOLUME',
    qualityStatus: 'FAIL',
  ),
  DefectTypeModel(
    id: 6,
    defectCode: 'D5_PINHOLE',
    defectName: 'Pin Holes / Blow Holes',
    description: 'Microscopic gas void',
    category: 'THERMAL',
    qualityStatus: 'FAIL',
  ),
];

/// Modal bottom sheet allowing manual verification / status override of a single joint.
Future<DefectTypeModel?> showJointOverrideSheet({
  required BuildContext context,
  required InspectionJointModel joint,
  required List<DefectTypeModel> defectTypes,
  required String locale,
  bool useCurrentStatusPrefix = false,
}) {
  final bool isId = locale == 'id';
  return showModalBottomSheet<DefectTypeModel>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final currentLabel = joint.defectType?.defectCode != null
          ? AppStrings.defectName(
              joint.defectType!.defectCode,
              locale,
              fallback: joint.defectType!.defectName,
            )
          : joint.result;
      final prefix = useCurrentStatusPrefix
          ? (isId ? 'Status saat ini' : 'Current status')
          : (isId ? 'Prediksi AI' : 'AI Prediction');
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isId
                    ? 'Koreksi Manual • ${useCurrentStatusPrefix ? 'Titik' : 'Kaki'} #${joint.jointIndex}'
                    : 'Manual Override • Joint #${joint.jointIndex}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.slateBlueDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$prefix: $currentLabel (${(joint.confidence * 100).toStringAsFixed(0)}%)',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              ...defectTypes.map((dt) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    dt.isPass ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded,
                    color: dt.isPass ? AppTheme.passGreen : AppTheme.failRed,
                  ),
                  title: Text(
                    AppStrings.defectName(dt.defectCode, locale, fallback: dt.defectName),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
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
}

/// Interactive pinch-to-zoom dialog for annotated PCB inspection photos.
void showInspectionImageDialog({
  required BuildContext context,
  required String imagePath,
  required String errorText,
}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, minHeight: 240),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Image.file(
                File(imagePath),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => SizedBox(
                  width: 260,
                  height: 220,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 42),
                      const SizedBox(height: 10),
                      Text(
                        errorText,
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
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
    ),
  );
}
