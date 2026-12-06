import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solderlab/data/database/app_database.dart';
import 'package:solderlab/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDocDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.customDbName = inMemoryDatabasePath;
    tempDocDir = Directory.systemTemp.createTempSync('solderlab_smoke_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async {
      return tempDocDir.path;
    });
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      if (tempDocDir.existsSync()) {
        tempDocDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  testWidgets('SolderLab App boots through SplashScreen into Home dashboard cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: SolderLabApp(),
      ),
    );
    expect(find.text('SolderLab'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2400));
    for (int i = 0; i < 40; i++) {
      if (find.text('Start New Solder Inspection').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Start New Solder Inspection'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
