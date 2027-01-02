import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/app_model.dart';
import 'package:storyleaf/application/reading_session.dart';
import 'package:storyleaf/domain/reading.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/local_alignment.dart';
import 'package:storyleaf/domain/speech.dart';
import 'package:storyleaf/infrastructure/adapters.dart';
import 'package:storyleaf/infrastructure/parakeet_recognizer.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/presentation/listening_wave.dart';
import 'package:storyleaf/presentation/reader.dart';
import 'package:storyleaf/presentation/story_app.dart';

import 'widget_test.dart' show MemoryVoice;

// Test boundary only: deterministic recognized words and PCM. This does not
// replace the real Parakeet adapter replay test or the device microphone.
class _ControlledRecognizer implements SpeechRecognizer {
  List<String> words = [];
  Completer<void>? openGate;
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      const EngineAvailability(Availability.ready);
  @override
  Future<SpeechSession> open(AudioConfig config, BookLanguage language) async {
    await openGate?.future;
    return _ControlledSession(config, words);
  }
}

class _ControlledSession implements SpeechSession {
  final AudioConfig config;
  final List<String> words;
  final controller = StreamController<RecognitionUpdate>.broadcast();
  _ControlledSession(this.config, this.words);
  @override
  Stream<RecognitionUpdate> get updates => controller.stream;
  RecognitionUpdate event(bool finalResult) => RecognitionUpdate(
    config,
    'test',
    finalResult ? 2 : 1,
    finalResult,
    const SampleInterval(0, 320),
    [
      for (final word in words)
        RecognizedToken(word, interval: const SampleInterval(0, 320)),
    ],
  );
  @override
  Future<void> accept(AudioChunk chunk) async {
    controller.add(event(false));
  }

  @override
  Future<void> finish() async {
    controller.add(event(true));
    await controller.close();
  }

  @override
  Future<void> cancel() => controller.close();
}

class _ControlledMic implements AudioSource {
  final controller = StreamController<AudioChunk>();
  AudioConfig? config;
  bool stopped = false;
  @override
  Stream<AudioChunk> start(AudioConfig c) {
    config = c;
    return controller.stream;
  }

  void emit() => controller.add(
    AudioChunk(config!, 0, Int16List.fromList(List.filled(320, 8000))),
  );
  @override
  Future<void> stop() async {
    stopped = true;
    if (!controller.isClosed) await controller.close();
  }
}

Future<void> _wait(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++)
    await Future<void>.delayed(const Duration(milliseconds: 20));
  expect(condition(), isTrue);
}

void main() {
  testWidgets(
    'Real reading controls start explicit capture, show preliminary progress, pause and persist',
    (tester) async {
      final recognizer = _ControlledRecognizer();
      final audio = _ControlledMic();
      final store = await tester.runAsync(() async {
        sqfliteFfiInit();
        return ReadingStore.open(databaseFactoryFfi, inMemoryDatabasePath);
      });
      final model = StoryModel(
        store: store!,
        templates: MemoryVoice(),
        recognizer: recognizer,
        aligner: const LocalReadingAligner(),
        enrollment: UnavailableEnrollment(),
        verifier: UnavailableVerifier(),
        policy: const LocalTextCompletionPolicy(),
        audioSourceFactory: () => audio,
      );
      await tester.runAsync(() async {
        await model.initialize();
        await model.createProfile('Test', '1234');
      });
      final book = model.books.first;
      recognizer.words = book.words.take(8).map((w) => w.text).toList();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: ReaderScreen(model, book)));
      await tester.pumpAndSettle();
      expect(
        audio.config,
        isNull,
        reason: 'Never automatically start microphone',
      );
      await tester.tapAt(const Offset(512, 384));
      await tester.pumpAndSettle();
      final start = find.text('Start reading aloud');
      expect(start, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(start);
        await _wait(() => model.session?.active == true && !model.readingBusy);
        audio.emit();
        await _wait(() => model.session?.provisional.isNotEmpty == true);
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ListeningWave), findsOneWidget);
      expect(
        model.coverage(book).words,
        isEmpty,
        reason: 'Provisional words are not persisted',
      );
      // Keyboard page navigation remains responsive while capture is active;
      // the older utterance still aligns to the previous visible page.
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await _wait(() => (model.bookmarks[book.id] ?? 0) > 0);
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(model.session?.active, isTrue);
      await tester.runAsync(() async {
        await tester.tap(find.byType(ListeningWave));
        await _wait(() => model.session == null && !model.readingBusy);
      });
      await tester.pumpAndSettle();
      expect(audio.stopped, isTrue);
      expect(model.coverage(book).words.length, 8);
      expect(find.byType(ListeningWave), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await model.refresh();
        await store.close();
      });
    },
  );
  testWidgets(
    'Book details Read aloud opens saved word and persists final position',
    (tester) async {
      final recognizer = _ControlledRecognizer();
      final audio = _ControlledMic();
      final store = await tester.runAsync(() async {
        sqfliteFfiInit();
        return ReadingStore.open(databaseFactoryFfi, inMemoryDatabasePath);
      });
      final model = StoryModel(
        store: store!,
        templates: MemoryVoice(),
        recognizer: recognizer,
        aligner: const LocalReadingAligner(),
        enrollment: UnavailableEnrollment(),
        verifier: UnavailableVerifier(),
        policy: const LocalTextCompletionPolicy(),
        audioSourceFactory: () => audio,
      );
      const start = 1000;
      await tester.runAsync(() async {
        await model.initialize();
        await model.createProfile('Test', '1234');
        await model.bookmark(model.books.first, start);
      });
      final book = model.books.first;
      recognizer.words = book.words
          .skip(start)
          .take(8)
          .map((w) => w.text)
          .toList();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(StoryApp(model));
      await tester.pumpAndSettle();
      final title = find.text(book.title).last;
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('Read aloud'), findsOneWidget);
      expect(audio.config, isNull);
      await tester.runAsync(() async {
        await tester.tap(find.text('Read aloud'));
        await _wait(() => model.bookmarks[book.id] == start);
        // The bookmark write precedes navigation.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(
        tester.widget<ReaderScreen>(find.byType(ReaderScreen)).startWord,
        start,
      );
      Future<void> pumpUntil(bool Function() condition) async {
        for (var i = 0; i < 100 && !condition(); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(condition(), isTrue);
      }

      await pumpUntil(
        () => model.session?.active == true && !model.readingBusy,
      );
      final layout = model.readerLayouts[book.id]!;
      final page = (layout.pageFor(start) ~/ 2) * 2;
      expect(layout.pages[page + 1].end, greaterThanOrEqualTo(start + 8));
      audio.emit();
      await pumpUntil(() => model.session?.provisional.isNotEmpty == true);
      expect(model.bookmarks[book.id], start);
      expect(
        await tester.runAsync(() => store.bookmark(model.profile!.id, book.id)),
        start,
      );
      unawaited(model.stopReading());
      await pumpUntil(() => model.session == null && !model.readingBusy);
      expect(
        await tester.runAsync(() => store.bookmark(model.profile!.id, book.id)),
        start + 8,
      );
      await tester.pumpAndSettle();
      expect(
        model.coverage(book).words,
        containsAll(List.generate(8, (i) => start + i)),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Exit reading'));
        await _wait(() => !model.readingBusy);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.byType(BookDetails), findsOneWidget);
      expect(model.bookmarks[book.id], start + 8);
      await tester.runAsync(() async {
        await tester.tap(find.text('Read'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      final reader = tester.widget<ReaderScreen>(find.byType(ReaderScreen));
      expect(reader.startWord, start + 8);
      expect(reader.readAloud, isFalse);
      expect(model.session, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await model.refresh();
        await store.close();
      });
    },
  );
  test('Missing model and unvalidated language are unavailable without loading native engine', () async {
    const recognizer = ParakeetRecognizer('nonexistent-model-test');
    expect(
      (await recognizer.checkAvailability(BookLanguage.en)).state,
      Availability.unavailable,
    );
    expect(
      (await recognizer.checkAvailability(BookLanguage.ru)).state,
      Availability.unsupportedLanguage,
    );
  });
  test('Exit during model preparation never starts microphone or creates a reading session', () async {
    sqfliteFfiInit();
    final store = await ReadingStore.open(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    final recognizer = _ControlledRecognizer()..openGate = Completer<void>();
    final book = BookEdition.fromJson({
      'id': 'b',
      'title': 't',
      'author': 'a',
      'source': 's',
      'language': 'en',
      'chapters': [
        {
          'title': 'p',
          'paragraphs': ['The sky is blue.'],
        },
      ],
    });
    final source = _ControlledMic();
    final controller = ReadingSessionController(
      store: store,
      recognizer: recognizer,
      aligner: const LocalReadingAligner(),
      book: book,
      profile: const Profile('p', 'Reader'),
      clock: SystemClock(),
      onChanged: () {},
    );
    var wanted = true;
    final start = controller.start(
      WordRange(0, book.words.length),
      audio: source,
      stillWanted: () => wanted,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    wanted = false;
    recognizer.openGate!.complete();
    await start;
    expect(source.config, isNull);
    expect(controller.active, isFalse);
    expect(await store.sessions('p'), isEmpty);
    await store.close();
  });
}
