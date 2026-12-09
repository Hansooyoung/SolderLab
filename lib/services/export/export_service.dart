import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../core/constants/app_constants.dart';
import '../../core/localization/app_strings.dart';
import '../../data/models/inspection_model.dart';

/// Service Ekspor Data Riwayat Inspeksi (CSV & PDF)
class ExportService {
  static const MethodChannel _platformChannel = MethodChannel('com.solderlab.app/platform');

  /// Netralkan karakter pemicu formula Excel/Calc (CWE-1236) termasuk setelah spasi awal, dan escape tanda kutip CSV.
  static String escapeCsvCell(dynamic val) {
    var text = val?.toString() ?? '';
    if (text.isNotEmpty) {
      final first = text[0];
      final trimmed = text.trimLeft();
      final trimmedFirst = trimmed.isNotEmpty ? trimmed[0] : '';
      final parsedMinus = trimmedFirst == '-' ? double.tryParse(trimmed) : null;
      final isFormulaPrefix = first == '\t' ||
          first == '\r' ||
          first == '\n' ||
          trimmedFirst == '=' ||
          trimmedFirst == '+' ||
          trimmedFirst == '@' ||
          trimmedFirst == '\t' ||
          trimmedFirst == '\r' ||
          (trimmedFirst == '-' && trimmed.length > 1 && (parsedMinus == null || !parsedMinus.isFinite));
      if (isFormulaPrefix) {
        text = "'$text";
      }
    }
    return '"${text.replaceAll('"', '""')}"';
  }

  /// Konversi karakter Unicode non-ASCII agar Helvetica PDF bebas peringatan font.
  static String _pdfAscii(String input) {
    return input
        .replaceAll('°', ' deg')
        .replaceAll('•', '|')
        .replaceAll('✓', 'x')
        .replaceAll('→', '->')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('≤', '<=')
        .replaceAll('≥', '>=')
        .replaceAll(RegExp(r'[^\x20-\x7E\r\n\t]'), '');
  }

  static Future<Directory> _ensureExportDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${appDir.path}/exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    return exportDir;
  }

  /// Bersihkan berkas ekspor lama agar folder exports/ tidak membengkak.
  static Future<void> pruneExports({int keepLatest = 10}) async {
    try {
      final exportDir = await _ensureExportDir();
      final files = await exportDir
          .list(followLinks: false)
          .where((e) => e is File)
          .cast<File>()
          .toList();
      if (files.length <= keepLatest) return;

      final entries = <({File file, DateTime modified})>[];
      for (final f in files) {
        final stat = await f.stat();
        entries.add((file: f, modified: stat.modified));
      }
      entries.sort((a, b) => b.modified.compareTo(a.modified));
      for (int i = keepLatest; i < entries.length; i++) {
        await entries[i].file.delete();
      }
    } catch (e, st) {
      developer.log('Prune exports skipped: $e', name: 'ExportService', stackTrace: st);
    }
  }

  /// Hapus seluruh berkas temp ekspor di folder exports/
  static Future<int> clearExports() async {
    int deleted = 0;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final exportDir = Directory('${appDir.path}/exports');
      if (await exportDir.exists()) {
        await for (final entity in exportDir.list(followLinks: false)) {
          if (entity is File) {
            await entity.delete();
            deleted++;
          }
        }
      }
      if (Platform.isAndroid) {
        try {
          final stagedDeleted = await _platformChannel.invokeMethod<int>('clearShareExports');
          deleted += stagedDeleted ?? 0;
        } on MissingPluginException {
          // Abaikan pada environment unit test non-Android
        } catch (e, st) {
          developer.log('Clear staged share exports skipped: $e', name: 'ExportService', stackTrace: st);
        }
      }
    } catch (e, st) {
      developer.log('Clear exports skipped: $e', name: 'ExportService', stackTrace: st);
    }
    return deleted;
  }

  /// Buka Share Sheet sistem Android lewat scoped FileProvider agar file mudah diambil user.
  static Future<bool> shareExportFile(
    String filePath, {
    required String mimeType,
    required String title,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _platformChannel.invokeMethod<bool>('shareExportFile', {
        'path': filePath,
        'mimeType': mimeType,
        'title': title,
      });
      return ok ?? false;
    } catch (e, st) {
      developer.log('Share intent dilewati: $e', name: 'ExportService', stackTrace: st);
      return false;
    }
  }

  /// Ekspor Riwayat Inspeksi ke Berkas CSV Terstruktur (UTF-8 BOM + CRLF)
  static Future<String> exportToCsv(
    List<InspectionModel> inspections, {
    String locale = 'en',
  }) async {
    final List<List<dynamic>> rows = [
      [
        'Inspection Code',
        'Date Time',
        'Board Type',
        'Total Joints',
        'Pass Count',
        'Fail Count',
        'Uncertain Count',
        'Overall Result',
        'Yield Rate (%)',
        'Inference Time (ms)',
        'Joint Index',
        'Joint Result',
        'Defect Code',
        'Defect Name',
        'Confidence',
      ]
    ];

    for (final insp in inspections) {
      final boardText = AppConstants.boardLabel(insp.boardType, locale: locale);
      if (insp.joints.isEmpty) {
        rows.add([
          insp.inspectionCode,
          insp.inspectedAt,
          boardText,
          insp.totalJoints,
          insp.passCount,
          insp.failCount,
          insp.uncertainCount,
          insp.overallResult,
          insp.passRate.toStringAsFixed(1),
          insp.totalInferenceTimeMs,
          '-',
          '-',
          '-',
          '-',
          '-',
        ]);
      } else {
        for (final joint in insp.joints) {
          final code = joint.defectType?.defectCode;
          final defectLabel = code != null
              ? AppStrings.defectName(code, locale, fallback: joint.defectType?.defectName)
              : (joint.defectType?.defectName ?? '-');
          rows.add([
            insp.inspectionCode,
            insp.inspectedAt,
            boardText,
            insp.totalJoints,
            insp.passCount,
            insp.failCount,
            insp.uncertainCount,
            insp.overallResult,
            insp.passRate.toStringAsFixed(1),
            insp.totalInferenceTimeMs,
            joint.jointIndex,
            joint.result,
            code ?? '-',
            defectLabel,
            joint.confidence.toStringAsFixed(3),
          ]);
        }
      }
    }

    final csvLines = rows.map((row) => row.map(escapeCsvCell).join(','));
    final csvString = '\uFEFF${csvLines.join('\r\n')}\r\n';

    final exportDir = await _ensureExportDir();
    final filePath = '${exportDir.path}/SolderLab_Export_${DateTime.now().millisecondsSinceEpoch}.csv';
    final file = File(filePath);
    await file.writeAsString(csvString);
    await pruneExports(keepLatest: 10);

    return filePath;
  }

  /// Ekspor Laporan Formal Sesi Inspeksi ke Format PDF Multi-Halaman
  static Future<String> exportInspectionToPdf(
    InspectionModel inspection, {
    String locale = 'en',
  }) async {
    final bool isId = locale == 'id';
    final pdf = pw.Document();

    final statusBadgeText = inspection.isPass
        ? (isId ? 'LULUS' : 'PASS')
        : (inspection.isFail ? 'REWORK' : (isId ? 'TINJAU' : 'REVIEW'));
    final boardDisplay = _pdfAscii(AppConstants.boardLabel(inspection.boardType, locale: locale));

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        footer: (pw.Context context) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Divider(thickness: 1, color: PdfColors.grey400),
            pw.SizedBox(height: 6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  isId
                      ? 'SolderLab | Inspeksi Mutu Solder Elektronika On-Device'
                      : 'SolderLab | On-Device PCB Solder Quality Inspection',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
                pw.Text(
                  isId
                      ? 'Standar IPC-A-610 | Hal ${context.pageNumber}/${context.pagesCount}'
                      : 'IPC-A-610 Visual Standard | Page ${context.pageNumber}/${context.pagesCount}',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
              ],
            ),
          ],
        ),
        build: (pw.Context context) => [
          // Header Laporan
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      isId ? 'LAPORAN HASIL INSPEKSI SOLDERLAB' : 'SOLDERLAB INSPECTION REPORT',
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      isId
                          ? 'Standar Mutu: Inspeksi Visual Solder Elektronika (IPC-A-610)'
                          : 'Quality Standard: Electronics Solder Visual Inspection (IPC-A-610)',
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: inspection.isPass
                      ? PdfColors.green100
                      : (inspection.isFail ? PdfColors.red100 : PdfColors.amber100),
                  border: pw.Border.all(
                    color: inspection.isPass
                        ? PdfColors.green800
                        : (inspection.isFail ? PdfColors.red800 : PdfColors.amber800),
                  ),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Text(
                  statusBadgeText,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    color: inspection.isPass
                        ? PdfColors.green900
                        : (inspection.isFail ? PdfColors.red900 : PdfColors.amber900),
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Divider(thickness: 1, color: PdfColors.grey400),
          pw.SizedBox(height: 10),

          // Metadata Grid
          pw.Table(
            columnWidths: {
              0: const pw.FlexColumnWidth(1.5),
              1: const pw.FlexColumnWidth(2.5),
              2: const pw.FlexColumnWidth(1.5),
              3: const pw.FlexColumnWidth(2.5),
            },
            children: [
              pw.TableRow(children: [
                pw.Text(isId ? 'Kode Sesi:' : 'Session Code:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(_pdfAscii(inspection.inspectionCode), style: const pw.TextStyle(fontSize: 10)),
                pw.Text(isId ? 'Tipe Papan:' : 'Board Type:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(boardDisplay, style: const pw.TextStyle(fontSize: 10)),
              ]),
              pw.TableRow(children: [
                pw.Text(isId ? 'Waktu Uji:' : 'Timestamp:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(_pdfAscii(inspection.inspectedAt), style: const pw.TextStyle(fontSize: 10)),
                pw.Text(isId ? 'Latensi AI:' : 'AI Latency:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text('${inspection.totalInferenceTimeMs} ms', style: const pw.TextStyle(fontSize: 10)),
              ]),
              pw.TableRow(children: [
                pw.Text(isId ? 'Total Titik:' : 'Total Joints:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(
                  isId ? '${inspection.totalJoints} Titik Solder' : '${inspection.totalJoints} Solder Joints',
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(isId ? 'Tingkat Kerapian:' : 'Optimal Rate:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text('${inspection.passRate.toStringAsFixed(1)}% Optimal', style: const pw.TextStyle(fontSize: 10)),
              ]),
            ],
          ),
          pw.SizedBox(height: 16),

          // Tabel Rincian Titik Solder (Joints)
          pw.Text(
            isId ? 'RINCIAN SAMBUNGAN SOLDER PER TITIK' : 'PER-JOINT SOLDER INSPECTION DETAILS',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),

          pw.TableHelper.fromTextArray(
            headers: isId
                ? ['Titik #', 'Hasil', 'Kode Cacat', 'Deskripsi Mutu', 'Confidence']
                : ['Joint #', 'Result', 'Defect Code', 'Quality Description', 'Confidence'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignment: pw.Alignment.centerLeft,
            data: inspection.joints.map((joint) {
              final statusTxt = joint.isPass
                  ? 'OPTIMAL'
                  : (joint.isFail ? 'REWORK' : (isId ? 'TINJAU' : 'REVIEW'));
              final code = joint.defectType?.defectCode ?? (joint.isPass ? 'PASS_NORMAL' : '-');
              final descFallback = joint.isPass
                  ? (isId ? 'Optimal (Meniskus Cekung)' : 'Optimal (Concave Meniscus)')
                  : (joint.isFail
                      ? (isId ? 'Perlu Rework' : 'Rework Required')
                      : (isId ? 'Perlu Tinjauan' : 'Manual Review'));
              final desc = joint.defectType?.defectCode != null
                  ? AppStrings.defectName(joint.defectType!.defectCode, locale, fallback: joint.defectType!.defectName)
                  : descFallback;
              return [
                isId ? 'Titik ${joint.jointIndex}' : 'Joint ${joint.jointIndex}',
                statusTxt,
                _pdfAscii(code),
                _pdfAscii(desc),
                '${(joint.confidence * 100).toStringAsFixed(1)}%',
              ];
            }).toList(),
          ),
        ],
      ),
    );

    final exportDir = await _ensureExportDir();
    final safeCode = inspection.inspectionCode.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final prefix = isId ? 'Laporan' : 'SolderLab_Report';
    final filePath = '${exportDir.path}/${prefix}_$safeCode.pdf';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());
    await pruneExports(keepLatest: 10);

    return filePath;
  }
}
