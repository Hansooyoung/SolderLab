import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bounding_box.dart';
import '../../data/models/inspection_joint_model.dart';

/// Overlay Bounding Box Interaktif untuk Kamera & Review Hasil
class BoundingBoxOverlay extends StatelessWidget {
  final List<NormalizedBoundingBox> boxes;
  final List<InspectionJointModel>? inspectedJoints;
  final Function(int index)? onBoxTapped;

  const BoundingBoxOverlay({
    super.key,
    required this.boxes,
    this.inspectedJoints,
    this.onBoxTapped,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 0.0;
        final canvasSize = Size(w, h);
        final paint = CustomPaint(
          size: canvasSize,
          painter: _BoundingBoxPainter(
            boxes: List<NormalizedBoundingBox>.unmodifiable(boxes),
            inspectedJoints: inspectedJoints,
            canvasSize: canvasSize,
          ),
        );

        final handler = onBoxTapped;
        if (handler == null) return paint;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) {
            if (canvasSize.width <= 0 || canvasSize.height <= 0) return;
            final nx = (details.localPosition.dx / canvasSize.width).clamp(0.0, 1.0);
            final ny = (details.localPosition.dy / canvasSize.height).clamp(0.0, 1.0);
            for (int i = 0; i < boxes.length; i++) {
              final b = boxes[i];
              if (nx >= b.x && nx <= b.x + b.width && ny >= b.y && ny <= b.y + b.height) {
                handler(i);
                return;
              }
            }
          },
          child: paint,
        );
      },
    );
  }
}

class _BoundingBoxPainter extends CustomPainter {
  final List<NormalizedBoundingBox> boxes;
  final List<InspectionJointModel>? inspectedJoints;
  final Size canvasSize;

  _BoundingBoxPainter({
    required this.boxes,
    this.inspectedJoints,
    required this.canvasSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < boxes.length; i++) {
      final box = boxes[i];
      final rect = box.toPixelRect(canvasSize);

      Color boxColor = const Color(0xFF00E5FF);
      String label = 'PAD #${i + 1}';

      if (inspectedJoints != null && i < inspectedJoints!.length) {
        final joint = inspectedJoints![i];
        if (joint.isPass) {
          boxColor = AppTheme.passGreen;
          label = '#${joint.jointIndex} PASS';
        } else if (joint.isFail) {
          boxColor = AppTheme.failRed;
          label = '#${joint.jointIndex} ${joint.defectType?.defectCode ?? "FAIL"}';
        } else {
          boxColor = AppTheme.uncertainYellow;
          label = '#${joint.jointIndex} ?';
        }
      }

      // Draw box border
      final paint = Paint()
        ..color = boxColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;

      canvas.drawRect(rect, paint);

      // Draw label background clamped inside canvas edges
      final isWhite = boxColor == Colors.white || (boxColor.r >= 0.95 && boxColor.g >= 0.95 && boxColor.b >= 0.95);
      final textSpan = TextSpan(
        text: label,
        style: TextStyle(
          color: isWhite ? Colors.black : Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
        ),
      );
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();

      final double badgeWidth = textPainter.width + 6;
      const double badgeHeight = 14.0;
      final double maxLeft = math.max(0.0, size.width - badgeWidth);
      final double labelLeft = rect.left.clamp(0.0, maxLeft);
      final double labelTop = (rect.top >= badgeHeight + 2)
          ? rect.top - (badgeHeight + 1)
          : math.min(math.max(0.0, size.height - badgeHeight), rect.bottom + 2);

      final bgRect = Rect.fromLTWH(labelLeft, labelTop, badgeWidth, badgeHeight);
      final bgPaint = Paint()..color = boxColor;
      canvas.drawRect(bgRect, bgPaint);
      textPainter.paint(canvas, Offset(labelLeft + 3, labelTop + 1));
    }
  }

  @override
  bool shouldRepaint(covariant _BoundingBoxPainter oldDelegate) {
    return !listEquals(oldDelegate.boxes, boxes) ||
        !listEquals(oldDelegate.inspectedJoints, inspectedJoints) ||
        oldDelegate.canvasSize != canvasSize;
  }
}
