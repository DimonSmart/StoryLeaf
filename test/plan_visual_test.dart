import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/demo/demo_adapters.dart';
import 'package:storyleaf/demo/demo_driver.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/reading.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/story_app.dart';
import 'package:storyleaf/presentation/reader.dart';
import 'package:storyleaf/presentation/listening_wave.dart';

import 'widget_test.dart' show MemoryVoice;
import 'store_session_test.dart' show FakeClock;

void main() {
  testWidgets('Real demo plan and parent dashboard across completion', (
    tester,
  ) async {
    sqfliteFfiInit();
    final store = await tester.runAsync(
      () => ReadingStore.open(databaseFactoryFfi, inMemoryDatabasePath),
    );
    final m = StoryModel(
      store: store!,
      templates: MemoryVoice(),
      recognizer: ScriptedRecognizer(),
      aligner: ScriptedAligner(),
      enrollment: ScriptedEnrollment(),
      verifier: ScriptedVerifier(),
      policy: const ReferenceCompletionPolicy(),
      demoAction: runDemo,
      demo: true,
      clock: FakeClock(),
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
      m.parent = true;
      await m.assign(
        m.books.last,
        const WordRange(0, 300),
        GoalUnit.words,
        300,
      );
      await m.bookmark(m.books.last, 0);
      await m.playDemo(m.books.last, '120', const WordRange(0, 50));
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Widget screen(Widget home) => MaterialApp(
      theme: ThemeData(
        fontFamily: 'StorySans',
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff416b53)),
        scaffoldBackgroundColor: const Color(0xfffaf4e7),
      ),
      home: home,
    );
    await tester.pumpWidget(screen(ReaderScreen(m, m.books.last)));
    await tester.pumpAndSettle();
    expect(m.planFor(m.books.last)!.status, PlanStatus.active);
    expect(find.byType(ListeningWave), findsOneWidget);
    expect(
      tester
          .widget<Container>(find.byKey(const ValueKey('wave-bar-4')))
          .constraints!
          .maxHeight,
      3,
    );
    m.demoPlaying = true; // Explicit synthetic speech activity.
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pump(const Duration(milliseconds: 90));
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/demo-listening.png'),
    );
    expect(
      tester
          .widget<Container>(find.byKey(const ValueKey('wave-bar-4')))
          .constraints!
          .maxHeight,
      greaterThan(3),
    );
    m.demoPlaying = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/demo-goal-before.png'),
    );
    await tester.tapAt(const Offset(512, 384));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/demo-goal-overlay.png'),
    );
    await tester.tap(find.byTooltip('Hide controls'));
    await tester.pumpAndSettle();
    final initialBookmark = m.bookmarks[m.books.last.id] ?? 0;

    await tester.runAsync(() async {
      await m.playDemo(m.books.last, '100', const WordRange(0, 50));
      await m.playDemo(m.books.last, '80', const WordRange(0, 50));
      await m.stopReading();
    });
    await tester.pumpAndSettle();
    expect(m.planFor(m.books.last)!.status, PlanStatus.completed);
    expect(find.byType(ListeningWave), findsNothing);
    expect(m.bookmarks[m.books.last.id] ?? 0, initialBookmark);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ReaderScreen),
      matchesGoldenFile('goldens/demo-goal-complete.png'),
    );
    await tester.pumpWidget(screen(ParentScreen(m)));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ParentScreen),
      matchesGoldenFile('goldens/parent-dashboard.png'),
    );
    await tester.runAsync(() async {
      await m.setVoice(true);
      await m.enrollDemo();
    });
    await tester.pumpWidget(screen(PrivacyScreen(m)));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic template ready'), findsOneWidget);
    await expectLater(
      find.byType(PrivacyScreen),
      matchesGoldenFile('goldens/voice-enrollment.png'),
    );
    await tester.runAsync(() => m.setVoice(false));
    await tester.pumpAndSettle();
    expect(find.text('No demo template'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await store.close();
    });
  });
}
