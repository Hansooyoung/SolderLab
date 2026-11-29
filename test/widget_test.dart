import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qc_solder/data/database/app_database.dart';
import 'package:qc_solder/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  AppDatabase.customDbName = inMemoryDatabasePath;

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async {
    return Directory.systemTemp.path;
  });

  testWidgets('SolderLab App boots up to splash screen smoke test', (WidgetTester tester) async {
    // Build our app wrapped in ProviderScope and trigger a frame.
    await tester.pumpWidget(
      const ProviderScope(
        child: SolderLabApp(),
      ),
    );
    // Verifikasi tampilan awal splash screen SolderLab
    expect(find.text('SolderLab'), findsOneWidget);

    // Jalankan timer hingga inisialisasi selesai
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  });
}
