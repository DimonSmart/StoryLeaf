import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/domain/speech.dart';
import 'package:storyleaf/infrastructure/adapters.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/story_app.dart';
import 'package:storyleaf/presentation/reader.dart';

class MemoryVoice implements VoiceTemplateStore {
  VoiceTemplate? value;
  @override
  Future<VoiceTemplate?> load(String profile) async => value;
  @override
  Future<void> save(String profile, VoiceTemplate t) async {
    value = t;
  }

  @override
  Future<void> delete(String profile) async {
    value = null;
  }
}

void main() {
  testWidgets('library and tablet reader use real bundled books', (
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
      await m.initialize();
      await m.createProfile('Alex', '1234');
    });
    expect(m.books.first.chapters.length, 37);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(StoryApp(m));
    await tester.pump();
    expect(find.text('Your bookshelf'), findsOneWidget);
    expect(find.text('Филипок'), findsWidgets);
    await tester.pumpWidget(MaterialApp(home: ReaderScreen(m, m.books.last)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Exit reading'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsNothing);
    expect(
      find.textContaining('Recognition currently unavailable'),
      findsNothing,
    );
    await tester.tapAt(const Offset(512, 384));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next page'), findsOneWidget);
    expect(
      find.textContaining('Recognition currently unavailable'),
      findsOneWidget,
    );

    final before = m.coverage(m.books.last).words.length;
    final next = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'Next page',
    );
    if (tester.widget<IconButton>(next).onPressed != null) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(m.coverage(m.books.last).words.length, before);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.close);
  });
}
