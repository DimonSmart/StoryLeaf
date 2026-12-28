import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/infrastructure/adapters.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/reader.dart';

import 'widget_test.dart' show MemoryVoice;

void main() {
  testWidgets('Capture actual interactive curl frames for demonstration', (
    tester,
  ) async {
    sqfliteFfiInit();
    final store = await tester.runAsync(
      () => ReadingStore.open(databaseFactoryFfi, inMemoryDatabasePath),
    );
    final m = StoryModel(
      store: store!,
      templates: MemoryVoice(),
      recognizer: UnavailableRecognizer(),
      aligner: UnavailableAligner(),
      enrollment: UnavailableEnrollment(),
      verifier: UnavailableVerifier(),
    );
    await tester.runAsync(() async {
      await (FontLoader(
        'StorySerif',
      )..addFont(rootBundle.load('assets/fonts/Literata.ttf'))).load();
      await (FontLoader(
        'StorySans',
      )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      await m.initialize();
      await m.createProfile('Alex', '1234');
    });
    final b = m.books.last;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'StorySans',
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff416b53)),
        ),
        home: ReaderScreen(m, b),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> frame(int i) => expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('capture/frame_${i.toString().padLeft(3, '0')}.png'),
    );
    await frame(0);
    final gesture = await tester.startGesture(const Offset(980, 540));
    await gesture.moveTo(const Offset(948, 536));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    for (var i = 1; i <= 16; i++) {
      await gesture.moveTo(Offset(948 - i * 43, 536 - i * 7));
      await tester.pump(const Duration(milliseconds: 45));
      await frame(i);
    }
    await gesture.up();
    for (var i = 17; i <= 22; i++) {
      await tester.pump(const Duration(milliseconds: 55));
      await frame(i);
    }
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(m.bookmarks[b.id] ?? 0, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.close);
  }, skip: !const bool.fromEnvironment('STORYLEAF_CAPTURE'));
}
