import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/infrastructure/adapters.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/story_app.dart';
import 'package:storyleaf/presentation/reader.dart';
import 'package:storyleaf/presentation/listening_wave.dart';
import 'package:storyleaf/domain/book.dart';

import 'widget_test.dart' show MemoryVoice;

void main() {
  testWidgets('Real library and responsive reader render with local fonts', (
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
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(StoryApp(m));
    await tester.pumpAndSettle();
    // Decode the actual raster cover outside fake-time before capturing.
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/art/tom-sawyer.png'),
        tester.element(find.byType(LibraryScreen)),
      );
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(StoryApp),
      matchesGoldenFile('goldens/library-tablet.png'),
    );
    final b = m.books.last;
    Widget reader() => MaterialApp(
      theme: ThemeData(
        fontFamily: 'StorySans',
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff416b53),
          brightness: m.palette == 'dark' ? Brightness.dark : Brightness.light,
        ),
      ),
      home: ReaderScreen(m, b),
    );
    await tester.pumpWidget(reader());
    await tester.pumpAndSettle();
    expect(find.byType(ListeningWave), findsNothing);
    await tester.runAsync(() => m.startReading(b, const WordRange(0, 4)));
    await tester.pumpAndSettle();
    expect(find.byType(ListeningWave), findsNothing);
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-landscape.png'),
    );
    final drag = await tester.startGesture(const Offset(970, 420));
    await drag.moveTo(const Offset(890, 410));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await drag.moveTo(const Offset(690, 390));
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-curl.png'),
    );
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(m.bookmarks[b.id] ?? 0, 0);
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-portrait.png'),
    );
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-phone.png'),
    );
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-phone-landscape.png'),
    );
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(512, 384));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-controls.png'),
    );
    await tester.tap(find.byTooltip('Hide controls'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next page'), findsNothing);

    await tester.runAsync(
      () => m.settings(palette: 'dark', font: 28, reduced: true),
    );
    await tester.pumpWidget(reader());
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/reader-large-dark.png'),
    );
    final anchor = m.bookmarks[b.id] ?? 0;
    await tester.tapAt(const Offset(1000, 384));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(m.bookmarks[b.id] ?? 0, greaterThan(anchor));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.close);
  });
}
