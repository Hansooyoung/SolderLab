import 'dart:math';
import 'package:image/image.dart' as img;

/// Hasil Evaluasi Kualitas Citra (Image Quality Assessment)
class ImageQualityResult {
  final bool isAcceptable;
  final double blurScore; // Varians Laplacian / Gradient
  final double brightnessScore; // Rata-rata luminansi [0.0 - 255.0]
  final String status; // 'OPTIMAL', 'BLUR', 'TOO_DARK', 'TOO_BRIGHT'
  final String message;

  /// Machine-readable status code: 'OPTIMAL', 'TOO_DARK', 'TOO_BRIGHT', 'BLURRY'
  String get statusCode => status == 'BLUR' ? 'BLURRY' : status;

  const ImageQualityResult({
    required this.isAcceptable,
    required this.blurScore,
    required this.brightnessScore,
    required this.status,
    required this.message,
  });
}

/// Utilitas Penilaian Kualitas Citra Solder
class ImageQualityChecker {
  /// Evaluasi citra dari buffer memori byte gambar
  static ImageQualityResult evaluateImage(
    img.Image image, {
    double blurThreshold = 20.0,
    double minBrightness = 40.0,
    double maxBrightness = 225.0,
    String locale = 'en',
  }) {
    final bool isId = locale == 'id';

    // 1. Hitung Luminansi Rata-rata (Kecerahan) dengan step 2D proporsional (~10.000 sampel)
    double totalLuminance = 0;
    final int sampleStep = max(1, sqrt((image.width * image.height) / 10000).floor());
    int samplesCount = 0;

    for (int y = 0; y < image.height; y += sampleStep) {
      for (int x = 0; x < image.width; x += sampleStep) {
        final pixel = image.getPixel(x, y);
        // Standard Rec. 709 luma using package:image normalized [0..1] channels scaled to [0..255]
        final r = pixel.rNormalized * 255.0;
        final g = pixel.gNormalized * 255.0;
        final b = pixel.bNormalized * 255.0;
        final luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        totalLuminance += luma;
        samplesCount++;
      }
    }

    final double meanBrightness = samplesCount > 0 ? (totalLuminance / samplesCount) : 128.0;

    // 2. Cek Kecerahan Ekstrem
    if (meanBrightness < minBrightness) {
      return ImageQualityResult(
        isAcceptable: false,
        blurScore: 0,
        brightnessScore: meanBrightness,
        status: 'TOO_DARK',
        message: isId
            ? 'Pencahayaan terlalu gelap (${meanBrightness.toStringAsFixed(1)} < $minBrightness). Aktifkan lampu/flash.'
            : 'Lighting is too dark (${meanBrightness.toStringAsFixed(1)} < $minBrightness). Turn on the flash or bench light.',
      );
    }

    if (meanBrightness > maxBrightness) {
      return ImageQualityResult(
        isAcceptable: false,
        blurScore: 0,
        brightnessScore: meanBrightness,
        status: 'TOO_BRIGHT',
        message: isId
            ? 'Silau berlebih pada timah (${meanBrightness.toStringAsFixed(1)} > $maxBrightness). Kurangi pantulan lampu langsung.'
            : 'Excessive glare on solder (${meanBrightness.toStringAsFixed(1)} > $maxBrightness). Reduce direct light reflection.',
      );
    }

    // 3. Hitung Varians Ketajaman (Aproksimasi Laplacian Variance pada sampel tengah)
    final double sharpnessScore = _estimateSharpness(image);

    if (sharpnessScore < blurThreshold) {
      return ImageQualityResult(
        isAcceptable: false,
        blurScore: sharpnessScore,
        brightnessScore: meanBrightness,
        status: 'BLUR',
        message: isId
            ? 'Foto buram / tidak fokus (${sharpnessScore.toStringAsFixed(1)} < $blurThreshold). Tahan posisi kamera dengan stabil.'
            : 'Photo is blurry / out of focus (${sharpnessScore.toStringAsFixed(1)} < $blurThreshold). Hold the camera steady.',
      );
    }

    return ImageQualityResult(
      isAcceptable: true,
      blurScore: sharpnessScore,
      brightnessScore: meanBrightness,
      status: 'OPTIMAL',
      message: isId
          ? 'Kualitas citra optimal untuk analisis solder.'
          : 'Image quality is optimal for solder analysis.',
    );
  }

  /// Estimasi ketajaman menggunakan varians gradien piksel berdekatan top-quartile blok 4x4
  /// agar PCB jarang bertimah di tepi foto tidak salah terklasifikasi blur, sementara blur optik tetap tertolak.
  static double _estimateSharpness(img.Image image) {
    final int w = image.width;
    final int h = image.height;
    if (w < 16 || h < 16) return 100.0;

    final int step = max(2, ((w * 0.88) / 160).toInt());
    final cellVars = <double>[];

    for (int gy = 0; gy < 4; gy++) {
      for (int gx = 0; gx < 4; gx++) {
        final int x0 = (w * (0.06 + gx * 0.22)).toInt().clamp(0, w - 2);
        final int x1 = (w * (0.06 + (gx + 1) * 0.22)).toInt().clamp(x0 + 1, w - 1);
        final int y0 = (h * (0.06 + gy * 0.22)).toInt().clamp(0, h - 2);
        final int y1 = (h * (0.06 + (gy + 1) * 0.22)).toInt().clamp(y0 + 1, h - 1);

        double sumGrad = 0;
        double sumSqGrad = 0;
        int count = 0;

        for (int y = y0; y < y1; y += step) {
          for (int x = x0; x < x1; x += step) {
            final p0 = image.getPixel(x, y).luminanceNormalized;
            final pRight = image.getPixel(x + 1, y).luminanceNormalized;
            final pBottom = image.getPixel(x, y + 1).luminanceNormalized;

            final double dx = (pRight - p0) * 255.0;
            final double dy = (pBottom - p0) * 255.0;
            final double grad = sqrt(dx * dx + dy * dy);

            sumGrad += grad;
            sumSqGrad += grad * grad;
            count++;
          }
        }

        if (count > 1) {
          final double mean = sumGrad / count;
          final double variance = max(0.0, (sumSqGrad / count) - (mean * mean));
          cellVars.add(variance);
        }
      }
    }

    if (cellVars.isEmpty) return 100.0;
    cellVars.sort((a, b) => b.compareTo(a));
    final int take = min(4, cellVars.length);
    double sumTop = 0;
    for (int i = 0; i < take; i++) {
      sumTop += cellVars[i];
    }
    return sumTop / take;
  }
}
