// ignore_for_file: avoid_print
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:solderlab/services/ai/solder_localizer_service.dart';

void main() {
  test('REAL IMAGE TEST: Detect Solder Joints on Clean Open-Source PCB Fixtures', () async {
    for (final fixturePath in const [
      'test/fixtures/clean_tht_board_normal.jpg',
      'test/fixtures/clean_tht_board_defect.jpg',
    ]) {
      final file = File(fixturePath);
      expect(file.existsSync(), isTrue, reason: 'Open-source fixture must exist: $fixturePath');

      final bytes = file.readAsBytesSync();
      final decoded = img.decodeImage(bytes);
      expect(decoded, isNotNull);

      print('Loaded PCB Fixture $fixturePath: ${decoded!.width}x${decoded.height}');

      final detectedBoxes = SolderLocalizerService.detectSolderJoints(decoded);
      print('Stage-1 Candidate Proposals ($fixturePath): ${detectedBoxes.length} pads');

      expect(detectedBoxes.length, greaterThanOrEqualTo(5));

      for (final b in detectedBoxes) {
        expect(b.x, inInclusiveRange(0.0, 1.0));
        expect(b.y, inInclusiveRange(0.0, 1.0));
        expect(b.width, greaterThan(0.0));
        expect(b.height, greaterThan(0.0));
      }
    }
  });
}
