import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../../core/constants/app_constants.dart';
import '../../core/utils/bounding_box.dart';
import '../../core/utils/image_quality_checker.dart';
import 'solder_model_engine.dart';

/// Hasil pemindaian kamera real-time untuk pre-scan viewfinder
class LiveFrameAnalysis {
  final List<NormalizedBoundingBox> boxes;
  final String lightStatus; // 'OPTIMAL', 'DARK', 'GLARE'
  final String focusStatus; // 'SHARP', 'BLUR'
  final double averageLuma;

  const LiveFrameAnalysis({
    required this.boxes,
    required this.lightStatus,
    required this.focusStatus,
    required this.averageLuma,
  });
}

/// Service Pendeteksi & Lokalisasi Multi-Skala Titik Solder (Soldy-Net-V7 Stage 1)
/// Menggunakan Integral Image 7-Kanal Multi-Skala untuk menangkap dome mengilap maupun
/// kerucut THT matte sekaligus menolak kertas polos, meja kerja, teks silkscreen, dan kawat utuh.
class SolderLocalizerService {
  /// Transformasi koordinat bounding box ternormalisasi dari ruang sensor kamera mentah
  /// ke ruang orientasi layar viewfinder portrait/landscape sesuai [sensorOrientation].
  static List<NormalizedBoundingBox> rotateNormalizedBoxesForDisplay(
    List<NormalizedBoundingBox> boxes,
    int sensorOrientation,
  ) {
    final rot = ((sensorOrientation % 360) + 360) % 360;
    if (rot == 0 || boxes.isEmpty) return boxes;

    return boxes.map((b) {
      switch (rot) {
        case 90:
          final nx = (1.0 - (b.y + b.height)).clamp(0.0, 1.0);
          final ny = b.x.clamp(0.0, 1.0);
          return NormalizedBoundingBox(
            x: nx,
            y: ny,
            width: b.height.clamp(0.0, 1.0 - nx),
            height: b.width.clamp(0.0, 1.0 - ny),
          );
        case 180:
          final nx = (1.0 - (b.x + b.width)).clamp(0.0, 1.0);
          final ny = (1.0 - (b.y + b.height)).clamp(0.0, 1.0);
          return NormalizedBoundingBox(
            x: nx,
            y: ny,
            width: b.width.clamp(0.0, 1.0 - nx),
            height: b.height.clamp(0.0, 1.0 - ny),
          );
        case 270:
          final nx = b.y.clamp(0.0, 1.0);
          final ny = (1.0 - (b.x + b.width)).clamp(0.0, 1.0);
          return NormalizedBoundingBox(
            x: nx,
            y: ny,
            width: b.height.clamp(0.0, 1.0 - nx),
            height: b.width.clamp(0.0, 1.0 - ny),
          );
        default:
          return b;
      }
    }).toList();
  }

  /// Mendeteksi seluruh kandidat titik sambungan solder pada citra statis hasil foto.
  static List<NormalizedBoundingBox> detectSolderJoints(
    img.Image image, {
    int maxJoints = AppConstants.maxJointsPerScan,
  }) {
    final w = image.width;
    final h = image.height;
    if (w < 32 || h < 32) return [];

    const int workMax = 512;
    final double scale = math.min(1.0, workMax / math.max(w, h));
    final int nw = math.max(48, (w * scale).round());
    final int nh = math.max(48, (h * scale).round());
    final img.Image work = (w == nw && h == nh)
        ? image
        : img.copyResize(image, width: nw, height: nh, interpolation: img.Interpolation.linear);

    final int total = nw * nh;
    final rArr = Uint8List(total);
    final gArr = Uint8List(total);
    final bArr = Uint8List(total);
    final invCh = work.maxChannelValue > 0 ? 255.0 / work.maxChannelValue : 1.0;

    int idx = 0;
    for (int y = 0; y < nh; y++) {
      for (int x = 0; x < nw; x++) {
        final px = work.getPixel(x, y);
        rArr[idx] = (px.r * invCh).round().clamp(0, 255);
        gArr[idx] = (px.g * invCh).round().clamp(0, 255);
        bArr[idx] = (px.b * invCh).round().clamp(0, 255);
        idx++;
      }
    }

    return _proposeFromRgbBuffers(
      rArr: rArr,
      gArr: gArr,
      bArr: bArr,
      nw: nw,
      nh: nh,
      maxCands: maxJoints,
      rejectPaperScenes: true,
    );
  }

  /// Analisis kamera live full-color dari YUV420 Android / BGRA8888 + gate neural Soldy-Net-V7.
  static LiveFrameAnalysis analyzeLiveCameraFrame({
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
    SolderModelEngine? modelEngine,
  }) {
    if (width < 48 || height < 48 || bytesPerRow <= 0 || yPlaneBytes.isEmpty) {
      return const LiveFrameAnalysis(
        boxes: [],
        lightStatus: 'DARK',
        focusStatus: 'BLUR',
        averageLuma: 0,
      );
    }

    // Target downsampled live preview: ~192 px sisi panjang (< 1ms YUV->RGB decode!)
    const int liveMax = 192;
    final double sc = math.min(1.0, liveMax / math.max(width, height));
    final int tw = math.max(48, (width * sc).round());
    final int th = math.max(48, (height * sc).round());
    final int n = tw * th;

    final yGrid = Uint8List(n);
    final rGrid = Uint8List(n);
    final gGrid = Uint8List(n);
    final bGrid = Uint8List(n);
    final bool hasChroma = isBgra || (uPlaneBytes != null && vPlaneBytes != null);

    double lumaSum = 0.0;
    int lumaSamples = 0;
    int brightCount = 0;

    for (int dy = 0; dy < th; dy++) {
      final int sy = (dy * height / th).floor().clamp(0, height - 1);
      final int yRowOff = sy * bytesPerRow;
      final int uvy = sy >> 1;

      for (int dx = 0; dx < tw; dx++) {
        final int sx = (dx * width / tw).floor().clamp(0, width - 1);
        final int outIdx = dy * tw + dx;

        if (isBgra) {
          final int bOff = yRowOff + sx * 4;
          if (bOff >= 0 && bOff + 2 < yPlaneBytes.length) {
            final int b = yPlaneBytes[bOff] & 0xFF;
            final int g = yPlaneBytes[bOff + 1] & 0xFF;
            final int r = yPlaneBytes[bOff + 2] & 0xFF;
            final int yVal = (0.2126 * r + 0.7152 * g + 0.0722 * b).round().clamp(0, 255);
            yGrid[outIdx] = yVal;
            rGrid[outIdx] = r;
            gGrid[outIdx] = g;
            bGrid[outIdx] = b;
            lumaSum += yVal;
            lumaSamples++;
            if (yVal > 238) brightCount++;
          }
        } else {
          final int yOff = yRowOff + sx;
          final int yVal = (yOff >= 0 && yOff < yPlaneBytes.length) ? (yPlaneBytes[yOff] & 0xFF) : 0;
          yGrid[outIdx] = yVal;
          lumaSum += yVal;
          lumaSamples++;
          if (yVal > 238) brightCount++;

          if (hasChroma) {
            final int uvx = sx >> 1;
            final int pStride = (uvPixelStride != null && uvPixelStride > 0) ? uvPixelStride : 1;
            final int stride = (uvBytesPerRow != null && uvBytesPerRow > 0)
                ? uvBytesPerRow
                : (((width + 1) >> 1) * pStride);
            final int uvIdx = uvy * stride + uvx * pStride;
            final int uVal = (uvIdx >= 0 && uvIdx < uPlaneBytes!.length ? (uPlaneBytes[uvIdx] & 0xFF) : 128) - 128;
            final int vVal = (uvIdx >= 0 && uvIdx < vPlaneBytes!.length ? (vPlaneBytes[uvIdx] & 0xFF) : 128) - 128;
            rGrid[outIdx] = (yVal + ((1436 * vVal) >> 10)).clamp(0, 255);
            gGrid[outIdx] = (yVal - ((352 * uVal + 731 * vVal) >> 10)).clamp(0, 255);
            bGrid[outIdx] = (yVal + ((1815 * uVal) >> 10)).clamp(0, 255);
          } else {
            rGrid[outIdx] = yVal;
            gGrid[outIdx] = yVal;
            bGrid[outIdx] = yVal;
          }
        }
      }
    }

    final int denomSamples = math.max(1, lumaSamples);
    final double avgLuma = lumaSum / denomSamples;
    final String lightStatus = avgLuma < 45
        ? 'DARK'
        : ((avgLuma > 220 || (brightCount / denomSamples) > 0.42) ? 'GLARE' : 'OPTIMAL');

    // Hitung ketajaman Laplacian variance ROI tengah (mengikuti resolusi downsampled)
    double lapSum = 0.0, lapSqSum = 0.0;
    int lapCount = 0;
    final int rx0 = (tw * 0.20).round().clamp(1, tw - 2);
    final int rx1 = (tw * 0.80).round().clamp(rx0 + 1, tw - 1);
    final int ry0 = (th * 0.20).round().clamp(1, th - 2);
    final int ry1 = (th * 0.80).round().clamp(ry0 + 1, th - 1);

    for (int y = ry0; y < ry1; y++) {
      for (int x = rx0; x < rx1; x++) {
        final int idx = y * tw + x;
        final double lap = (4.0 * yGrid[idx] -
                yGrid[idx - 1] -
                yGrid[idx + 1] -
                yGrid[idx - tw] -
                yGrid[idx + tw])
            .abs();
        lapSum += lap;
        lapSqSum += lap * lap;
        lapCount++;
      }
    }
    final double lapMean = lapCount > 0 ? lapSum / lapCount : 0.0;
    final double lapVar = lapCount > 0 ? math.max(0.0, (lapSqSum / lapCount) - lapMean * lapMean) : 0.0;
    final String focusStatus = lapVar >= 14.0 ? 'SHARP' : 'BLUR';

    if (lightStatus == 'DARK' || focusStatus == 'BLUR') {
      return LiveFrameAnalysis(
        boxes: const [],
        lightStatus: lightStatus,
        focusStatus: focusStatus,
        averageLuma: avgLuma,
      );
    }

    // 1. Cek kelayakan PCB jika ada informasi warna YUV/BGRA (tolak meja kayu/tangan/dinding seketika)
    if (hasChroma && !_checkPcbPlausibilityRgb(rGrid, gGrid, bGrid, yGrid, n)) {
      return LiveFrameAnalysis(
        boxes: const [],
        lightStatus: lightStatus,
        focusStatus: focusStatus,
        averageLuma: avgLuma,
      );
    }

    // 2. Bangkitkan kandidat multi-skala di buffer downsampled (< 2ms!)
    final proposals = _proposeFromRgbBuffers(
      rArr: rGrid,
      gArr: gGrid,
      bArr: bGrid,
      nw: tw,
      nh: th,
      maxCands: math.min(maxJoints, 36),
      rejectPaperScenes: true,
    );

    if (proposals.isEmpty) {
      return LiveFrameAnalysis(
        boxes: const [],
        lightStatus: lightStatus,
        focusStatus: focusStatus,
        averageLuma: avgLuma,
      );
    }

    // 3. Jika model AI (Head A Binary Solder Gate) tersedia, verifikasi tiap kandidat live!
    if (modelEngine != null && (modelEngine.metadata.isV7 || modelEngine.metadata.isV6)) {
      final liveImg = img.Image(width: tw, height: th);
      int pi = 0;
      for (int y = 0; y < th; y++) {
        for (int x = 0; x < tw; x++) {
          liveImg.setPixelRgb(x, y, rGrid[pi], gGrid[pi], bGrid[pi]);
          pi++;
        }
      }
      final gateThr = modelEngine.metadata.gateHead?.threshold ?? 0.45;
      final verified = <NormalizedBoundingBox>[];
      for (final box in proposals) {
        final pw = math.max(8, (box.width * tw).round()).clamp(8, tw);
        final ph = math.max(8, (box.height * th).round()).clamp(8, th);
        final px1 = (box.x * tw).floor().clamp(0, tw - pw);
        final py1 = (box.y * th).floor().clamp(0, th - ph);
        final crop = img.copyCrop(liveImg, x: px1, y: py1, width: pw, height: ph);
        final solderScore = modelEngine.predictSolderGateScore(crop);
        if (solderScore >= gateThr) {
          verified.add(box);
          if (verified.length >= maxJoints) break;
        }
      }
      return LiveFrameAnalysis(
        boxes: verified,
        lightStatus: lightStatus,
        focusStatus: focusStatus,
        averageLuma: avgLuma,
      );
    }

    return LiveFrameAnalysis(
      boxes: proposals,
      lightStatus: lightStatus,
      focusStatus: focusStatus,
      averageLuma: avgLuma,
    );
  }

  /// Wrapper kompatibilitas mundur (Y-only luminance frame untuk unit test lama).
  static LiveFrameAnalysis analyzeLiveLuminanceFrame({
    required Uint8List yPlaneBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    int maxJoints = AppConstants.maxJointsLivePreview,
  }) {
    return analyzeLiveCameraFrame(
      yPlaneBytes: yPlaneBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      maxJoints: maxJoints,
    );
  }

  static bool _checkPcbPlausibilityRgb(
    Uint8List rArr,
    Uint8List gArr,
    Uint8List bArr,
    Uint8List yArr,
    int total,
  ) {
    int chromPcb = 0;
    int darkMask = 0;
    int glintPx = 0;
    int brightBg = 0;

    for (int i = 0; i < total; i++) {
      final int r = rArr[i];
      final int g = gArr[i];
      final int b = bArr[i];
      final int y = yArr[i];
      final int mx = math.max(r, math.max(g, b));
      final int mn = math.min(r, math.min(g, b));
      final int ch = mx - mn;

      final bool isGreen = (g > r + 10) && (g > b + 6);
      final bool isBlue = (b > r + 18) && (b > g + 6) && (g < b * 0.90);
      final bool isRed = (r > 70) && ((r - g) > 28) && (g < r * 0.62) && (b < r * 0.68);
      final bool isYellow = (r > 120) && (g > 105) && (b < g * 0.60);

      if (isGreen || isBlue || isRed || isYellow) chromPcb++;
      if (y < 62 && ch < 22) darkMask++;
      if (y > 165 && ch < 32) glintPx++;
      if (y > 195 && ch < 30) brightBg++;
    }

    final double chromFrac = chromPcb / total;
    final double brightFrac = brightBg / total;
    if (chromFrac >= 0.08 && (brightFrac < 0.45 || chromFrac >= 0.20)) return true;
    final double darkFrac = darkMask / total;
    final double glintFrac = glintPx / total;
    return darkFrac >= 0.22 && glintFrac >= 0.004 && glintFrac <= 0.24 && brightFrac < 0.40;
  }

  static int _integralQuery(Float64List ii, int stride, int y1, int x1, int y2, int x2, int nh, int nw) {
    final cy1 = y1.clamp(0, nh);
    final cy2 = y2.clamp(0, nh);
    final cx1 = x1.clamp(0, nw);
    final cx2 = x2.clamp(0, nw);
    return math.max(1, (cy2 - cy1) * (cx2 - cx1));
  }

  static double _boxSumClipped(Float64List ii, int stride, int y1, int x1, int y2, int x2, int nh, int nw) {
    final cy1 = y1.clamp(0, nh);
    final cy2 = y2.clamp(0, nh);
    final cx1 = x1.clamp(0, nw);
    final cx2 = x2.clamp(0, nw);
    return ii[cy2 * stride + cx2] - ii[cy1 * stride + cx2] - ii[cy2 * stride + cx1] + ii[cy1 * stride + cx1];
  }

  static List<NormalizedBoundingBox> _proposeFromRgbBuffers({
    required Uint8List rArr,
    required Uint8List gArr,
    required Uint8List bArr,
    required int nw,
    required int nh,
    required int maxCands,
    required bool rejectPaperScenes,
  }) {
    final int total = nw * nh;
    final yCh = Float32List(total);
    final chromaCh = Uint8List(total);
    final metalCh = Float32List(total);
    final coneMid = Uint8List(total);
    final glint = Uint8List(total);
    final silkWhite = Uint8List(total);
    final highFreq = Uint8List(total);

    int flatWhiteCount = 0;
    int chromPcbCount = 0;

    for (int i = 0; i < total; i++) {
      final int r = rArr[i];
      final int g = gArr[i];
      final int b = bArr[i];
      final double y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      final int mx = math.max(r, math.max(g, b));
      final int mn = math.min(r, math.min(g, b));
      final int ch = mx - mn;

      yCh[i] = y;
      chromaCh[i] = ch;
      final double mnVal = y - 1.25 * ch;
      metalCh[i] = mnVal > 0.0 ? (mnVal > 255.0 ? 255.0 : mnVal) : 0.0;
      coneMid[i] = (y >= 42.0 && y <= 210.0 && ch <= 45) ? 1 : 0;
      glint[i] = (y >= 150.0 && ch <= 44) ? 1 : 0;
      silkWhite[i] = (y >= 205.0 && ch <= 26) ? 1 : 0;

      if (y > 205.0 && ch < 24) flatWhiteCount++;
      if ((g > r + 10 && g > b + 6) ||
          (b > r + 18 && b > g + 6 && g < b * 0.90) ||
          (r > 70 && r - g > 28 && g < r * 0.62 && b < r * 0.68) ||
          (r > 120 && g > 105 && b < g * 0.60)) {
        chromPcbCount++;
      }
    }

    // Tolak gambar kertas putih/dinding polos secara deterministik
    if (rejectPaperScenes && (flatWhiteCount / total) > 0.70 && (chromPcbCount / total) < 0.04) {
      return [];
    }

    for (int y = 1; y < nh - 1; y++) {
      final int row = y * nw;
      for (int x = 1; x < nw - 1; x++) {
        final int idx = row + x;
        final double gx = (yCh[idx + 1] - yCh[idx - 1]).abs();
        final double gy = (yCh[idx + nw] - yCh[idx - nw]).abs();
        if (gx + gy > 75.0) highFreq[idx] = 1;
      }
    }

    // Build 7 Integral Images (stride = nw + 1)
    final int s = nw + 1;
    final int iiLen = (nh + 1) * s;
    final iiY = Float64List(iiLen);
    final iiY2 = Float64List(iiLen);
    final iiM = Float64List(iiLen);
    final iiCone = Float64List(iiLen);
    final iiG = Float64List(iiLen);
    final iiSilk = Float64List(iiLen);
    final iiHf = Float64List(iiLen);

    for (int y = 0; y < nh; y++) {
      double rY = 0, rY2 = 0, rM = 0, rCone = 0, rG = 0, rSilk = 0, rHf = 0;
      final int srcRow = y * nw;
      final int curRow = (y + 1) * s;
      final int prevRow = y * s;
      for (int x = 0; x < nw; x++) {
        final int si = srcRow + x;
        final double yv = yCh[si];
        rY += yv;
        rY2 += yv * yv;
        rM += metalCh[si];
        rCone += coneMid[si];
        rG += glint[si];
        rSilk += silkWhite[si];
        rHf += highFreq[si];

        final int cIdx = curRow + x + 1;
        final int pIdx = prevRow + x + 1;
        iiY[cIdx] = iiY[pIdx] + rY;
        iiY2[cIdx] = iiY2[pIdx] + rY2;
        iiM[cIdx] = iiM[pIdx] + rM;
        iiCone[cIdx] = iiCone[pIdx] + rCone;
        iiG[cIdx] = iiG[pIdx] + rG;
        iiSilk[cIdx] = iiSilk[pIdx] + rSilk;
        iiHf[cIdx] = iiHf[pIdx] + rHf;
      }
    }

    final int scaleBase = math.min(nw, nh);
    final radiiSet = <int>{};
    for (final fR in const [0.020, 0.030, 0.043, 0.061, 0.086, 0.118]) {
      radiiSet.add(math.max(4, (scaleBase * fR).round()));
    }
    final radii = radiiSet.toList()..sort();
    final int minRad = radii.first;

    final cands = <({double score, int cx, int cy, int rad})>[];

    for (final rad in radii) {
      final int outR = math.max(rad + 3, (rad * 1.55).round());
      final int step = math.max(3, rad ~/ 3);
      final int em = math.max(5, (rad * 0.75).round());
      if (nw <= em * 2 || nh <= em * 2) continue;
      final int cRad = math.max(3, (rad * 0.65).round());
      final double logBoost = math.log(math.max(1.0, rad / math.max(4.0, minRad.toDouble()))) * 4.5;

      for (int y = em; y < nh - em; y += step) {
        for (int x = em; x < nw - em; x += step) {
          final int inArea = _integralQuery(iiY, s, y - rad, x - rad, y + rad, x + rad, nh, nw);
          final double ySumIn = _boxSumClipped(iiY, s, y - rad, x - rad, y + rad, x + rad, nh, nw);
          final double yIn = ySumIn / inArea;
          if (yIn < 24.0) continue;

          final double y2In = _boxSumClipped(iiY2, s, y - rad, x - rad, y + rad, x + rad, nh, nw) / inArea;
          final double stdIn = math.sqrt(math.max(0.0, y2In - yIn * yIn));
          if (stdIn < 9.0) continue;

          final double mSumIn = _boxSumClipped(iiM, s, y - rad, x - rad, y + rad, x + rad, nh, nw);
          final double mIn = mSumIn / inArea;

          final int totArea = _integralQuery(iiY, s, y - outR, x - outR, y + outR, x + outR, nh, nw);
          final int outArea = math.max(1, totArea - inArea);
          final double yOut = (_boxSumClipped(iiY, s, y - outR, x - outR, y + outR, x + outR, nh, nw) - ySumIn) / outArea;
          final double mOut = (_boxSumClipped(iiM, s, y - outR, x - outR, y + outR, x + outR, nh, nw) - mSumIn) / outArea;

          final double domC = math.max(mIn - mOut, math.max(0.0, yOut - yIn) * 0.72);
          if (domC < 5.5) continue;

          final int at = _integralQuery(iiY, s, y - outR, x - rad, y - rad, x + rad, nh, nw);
          final int ab = _integralQuery(iiY, s, y + rad, x - rad, y + outR, x + rad, nh, nw);
          final int al = _integralQuery(iiY, s, y - rad, x - outR, y + rad, x - rad, nh, nw);
          final int ar = _integralQuery(iiY, s, y - rad, x + rad, y + rad, x + outR, nh, nw);

          final double yT = _boxSumClipped(iiY, s, y - outR, x - rad, y - rad, x + rad, nh, nw) / at;
          final double yB = _boxSumClipped(iiY, s, y + rad, x - rad, y + outR, x + rad, nh, nw) / ab;
          final double yL = _boxSumClipped(iiY, s, y - rad, x - outR, y + rad, x - rad, nh, nw) / al;
          final double yR = _boxSumClipped(iiY, s, y - rad, x + rad, y + rad, x + outR, nh, nw) / ar;

          final double mT = _boxSumClipped(iiM, s, y - outR, x - rad, y - rad, x + rad, nh, nw) / at;
          final double mB = _boxSumClipped(iiM, s, y + rad, x - rad, y + outR, x + rad, nh, nw) / ab;
          final double mL = _boxSumClipped(iiM, s, y - rad, x - outR, y + rad, x - rad, nh, nw) / al;
          final double mR = _boxSumClipped(iiM, s, y - rad, x + rad, y + outR, x + outR, nh, nw) / ar;

          final int encM = (mIn - mT > 4.0 ? 1 : 0) +
              (mIn - mB > 4.0 ? 1 : 0) +
              (mIn - mL > 4.0 ? 1 : 0) +
              (mIn - mR > 4.0 ? 1 : 0);
          final int encD = (yT - yIn > 8.0 ? 1 : 0) +
              (yB - yIn > 8.0 ? 1 : 0) +
              (yL - yIn > 8.0 ? 1 : 0) +
              (yR - yIn > 8.0 ? 1 : 0);
          if (math.max(encM, encD) < 2) continue;

          // Tolak garis kawat komponen 1D tipis memanjang (kaki komponen belum dipotong!)
          if (_isThinUncutWireOrBar(yCh, chromaCh, nw, nh, x, y, rad)) {
            continue;
          }

          final double gIn = _boxSumClipped(iiG, s, y - rad, x - rad, y + rad, x + rad, nh, nw);
          final double silkC = _boxSumClipped(iiSilk, s, y - rad, x - rad, y + rad, x + rad, nh, nw) / inArea;
          final double hfIn = _boxSumClipped(iiHf, s, y - rad, x - rad, y + rad, x + rad, nh, nw) / inArea;
          final int cArea = _integralQuery(iiCone, s, y - cRad, x - cRad, y + cRad, x + cRad, nh, nw);
          final double coneC = _boxSumClipped(iiCone, s, y - cRad, x - cRad, y + cRad, x + cRad, nh, nw) / cArea;

          final double stepEdge = math.max((yL - yR).abs(), (yT - yB).abs());
          final double silkPen = (hfIn > 0.20 && coneC < 0.24 && silkC > 0.08) ? 38.0 : 0.0;
          final double score = domC +
              math.min(24.0, stdIn * 0.35) +
              coneC * 24.0 +
              math.min(12.0, gIn * 1.2) +
              logBoost -
              0.45 * stepEdge -
              silkPen;

          if (score > 13.0) {
            cands.add((score: score, cx: x, cy: y, rad: rad));
          }
        }
      }
    }

    cands.sort((a, b) => b.score.compareTo(a.score));
    final kept = <({double score, int cx, int cy, int rad})>[];
    for (final c in cands) {
      bool clash = false;
      for (final k in kept) {
        final dx = c.cx - k.cx;
        final dy = c.cy - k.cy;
        final thr = 0.78 * (c.rad + k.rad);
        if (dx * dx + dy * dy < thr * thr) {
          clash = true;
          break;
        }
      }
      if (!clash) {
        kept.add(c);
        if (kept.length >= maxCands) break;
      }
    }

    return kept.map((c) {
      final double boxW = math.min(0.45, (2.0 * c.rad * 1.32) / nw);
      final double boxH = math.min(0.45, (2.0 * c.rad * 1.32) / nh);
      final double x0 = ((c.cx / nw) - boxW * 0.5).clamp(0.0, 1.0 - boxW);
      final double y0 = ((c.cy / nh) - boxH * 0.5).clamp(0.0, 1.0 - boxH);
      return NormalizedBoundingBox(x: x0, y: y0, width: boxW, height: boxH);
    }).toList();
  }

  /// Filter 1D + PCA Cepat untuk kawat kaki komponen lurus / silangan X kawat telanjang
  /// dengan penjaga kerucut solder matte (`coneMidFrac < 0.12`) agar tidak memangkas pad timah asli.
  static bool _isThinUncutWireOrBar(
    Float32List yCh,
    Uint8List chromaCh,
    int nw,
    int nh,
    int cx,
    int cy,
    int rad,
  ) {
    final int x0 = math.max(0, cx - rad);
    final int x1 = math.min(nw - 1, cx + rad);
    final int y0 = math.max(0, cy - rad);
    final int y1 = math.min(nh - 1, cy + rad);
    final int boxArea = math.max(1, (x1 - x0 + 1) * (y1 - y0 + 1));

    int coneMidCount = 0;
    int brightCount = 0;
    double sumX = 0, sumY = 0;
    double bestWireScore = -1.0;
    int wirePeakX = -1, wirePeakY = -1;

    for (int py = y0; py <= y1; py++) {
      final int rowOff = py * nw;
      for (int px = x0; px <= x1; px++) {
        final int idx = rowOff + px;
        final double yv = yCh[idx];
        final int ch = chromaCh[idx];
        if (yv >= 55.0 && yv < 148.0 && ch <= 22) {
          coneMidCount++;
        }
        if (yv >= 148.0 && ch <= 62) {
          brightCount++;
          sumX += px;
          sumY += py;
          if (yv >= 155.0) {
            final double ws = yv - 0.5 * ch;
            if (ws > bestWireScore) {
              bestWireScore = ws;
              wirePeakX = px;
              wirePeakY = py;
            }
          }
        }
      }
    }

    // Penjaga kerucut timah matte: titik solder sejati selalu memiliki skirt metalik netral matte
    if (coneMidCount / boxArea >= 0.14) {
      return false;
    }

    // 0. Solid core check (r >= 8): kawat lurus / crossing 3-4px hampir nol piksel berinti padat +/-2px
    final int wBox = x1 - x0 + 1;
    final int hBox = y1 - y0 + 1;
    if (rad >= 8 && brightCount > 0 && (brightCount / boxArea) <= 0.32 && wBox > 6 && hBox > 6) {
      int coreOk = 0;
      int coreArea = 0;
      for (int py = y0 + 2; py <= y1 - 2; py++) {
        for (int px = x0 + 2; px <= x1 - 2; px++) {
          coreArea++;
          final int i0 = py * nw + px;
          final int it = (py - 2) * nw + px;
          final int ib = (py + 2) * nw + px;
          final int il = i0 - 2;
          final int ir = i0 + 2;
          if (yCh[i0] >= 138.0 &&
              chromaCh[i0] <= 60 &&
              yCh[it] >= 138.0 &&
              chromaCh[it] <= 60 &&
              yCh[ib] >= 138.0 &&
              chromaCh[ib] <= 60 &&
              yCh[il] >= 138.0 &&
              chromaCh[il] <= 60 &&
              yCh[ir] >= 138.0 &&
              chromaCh[ir] <= 60) {
            coreOk++;
          }
        }
      }
      if (coreArea > 0 && (coreOk / coreArea) < 0.025) {
        return true;
      }
    }

    // 1. Evaluasi anisotropi & lebar minor PCA dari piksel metal terang di dalam kotak
    if (brightCount >= 5) {
      final double mx = sumX / brightCount;
      final double my = sumY / brightCount;
      double cxx = 0, cyy = 0, cxy = 0;
      for (int py = y0; py <= y1; py++) {
        final int rowOff = py * nw;
        for (int px = x0; px <= x1; px++) {
          final int idx = rowOff + px;
          if (yCh[idx] >= 148.0 && chromaCh[idx] <= 62) {
            final double dx = px - mx;
            final double dy = py - my;
            cxx += dx * dx;
            cyy += dy * dy;
            cxy += dx * dy;
          }
        }
      }
      final double denom = math.max(1, brightCount - 1).toDouble();
      cxx /= denom;
      cyy /= denom;
      cxy /= denom;
      final double tr = cxx + cyy;
      final double disc = math.sqrt(math.max(0.0, tr * tr - 4.0 * (cxx * cyy - cxy * cxy)));
      final double lam1 = math.max(1e-4, 0.5 * (tr + disc));
      final double lam2 = math.max(1e-4, 0.5 * (tr - disc));
      final double aniso = (lam1 - lam2) / (lam1 + lam2);
      final double minorStd = math.sqrt(lam2);
      final double majorStd = math.sqrt(lam1);
      final double majorLen = 2.0 * majorStd;
      final double fill = brightCount / boxArea;
      if (aniso >= 0.78 &&
          minorStd <= 2.40 &&
          (majorStd / math.max(0.4, minorStd)) >= 2.6 &&
          fill <= 0.30 &&
          majorLen >= math.max(4.2, rad * 0.55)) {
        return true;
      }
    }

    // 2. Uji 16-ray untuk batang sempit atau silangan X/+ dua kawat telanjang
    final int centerIdx = cy * nw + cx;
    final double cyVal = yCh[centerIdx];
    final int cVal = chromaCh[centerIdx];
    final bool isDarkBar = cyVal < 62.0 && cVal < 28;
    int anchorX = cx;
    int anchorY = cy;

    if (!isDarkBar && (cyVal < 145.0 || cVal > 60)) {
      if (wirePeakX < 0) return false;
      anchorX = wirePeakX;
      anchorY = wirePeakY;
    }

    final int rTrace = math.max(18, (rad * 1.65).round());
    const dirs = <List<double>>[
      [1.0, 0.0],
      [0.9239, 0.3827],
      [0.7071, 0.7071],
      [0.3827, 0.9239],
      [0.0, 1.0],
      [-0.3827, 0.9239],
      [-0.7071, 0.7071],
      [-0.9239, 0.3827],
      [-1.0, 0.0],
      [-0.9239, -0.3827],
      [-0.7071, -0.7071],
      [-0.3827, -0.9239],
      [0.0, -1.0],
      [0.3827, -0.9239],
      [0.7071, -0.7071],
      [0.9239, -0.3827],
    ];

    final rayLen = Int32List(16);
    for (int d = 0; d < 16; d++) {
      final double dx = dirs[d][0];
      final double dy = dirs[d][1];
      int reach = 0;
      int gap = 0;
      for (int s = 1; s <= rTrace; s++) {
        final int px = (anchorX + dx * s).round();
        final int py = (anchorY + dy * s).round();
        if (px < 0 || px >= nw || py < 0 || py >= nh) break;
        final int pi = py * nw + px;
        final bool hit = isDarkBar
            ? (yCh[pi] < 68.0 && chromaCh[pi] < 32)
            : (yCh[pi] > 132.0 && chromaCh[pi] < 62);
        if (hit) {
          reach = s;
          gap = 0;
        } else {
          gap++;
          if (gap > 2) break;
        }
      }
      rayLen[d] = reach;
    }

    int maxDiam = 0;
    int perpDiam = 9999;
    int longSpokes = 0;
    final int spokeThr = math.max(10, (rTrace * 0.72).round());
    for (int d = 0; d < 16; d++) {
      if (rayLen[d] >= spokeThr) longSpokes++;
    }
    for (int d = 0; d < 8; d++) {
      final int axD = rayLen[d] + rayLen[d + 8];
      if (axD > maxDiam) {
        maxDiam = axD;
        final int pIdx = (d + 4) % 8;
        perpDiam = rayLen[pIdx] + rayLen[pIdx + 8];
      }
    }

    if (maxDiam >= math.max(12, (rad * 1.40).round()) &&
        perpDiam <= math.max(7, (rad * 0.35).round()) &&
        maxDiam / math.max(1, perpDiam) >= 2.8) {
      return true;
    }

    if (!isDarkBar && longSpokes >= 3) {
      final sortedRays = rayLen.toList()..sort();
      if (sortedRays[3] <= 4) return true;
    }
    return false;
  }

  /// Deteksi kualitas cepat kompatibel legacy (hanya dipakai jika ada caller langsung).
  static ImageQualityResult evaluateQuick(img.Image image, {String locale = 'en'}) =>
      ImageQualityChecker.evaluateImage(image, locale: locale);
}
