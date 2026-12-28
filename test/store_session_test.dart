import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/reading_session.dart';
import 'package:storyleaf/demo/demo_adapters.dart';
import 'package:storyleaf/demo/demo_driver.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/reading.dart';
import 'package:storyleaf/domain/speech.dart';
import 'package:storyleaf/infrastructure/store.dart';
import 'package:storyleaf/infrastructure/adapters.dart';

import 'domain_test.dart' show bookOf, fact;

class FakeClock implements Clock {
  DateTime value = DateTime(2026, 1, 1, 12);
  @override
  DateTime now() => value;
}

class TestAudio implements AudioSource {
  final chunks = StreamController<AudioChunk>();
  AudioConfig? config;
  @override
  Stream<AudioChunk> start(AudioConfig c) {
    config = c;
    return chunks.stream;
  }

  void send(int amplitude) {
    chunks.add(
      AudioChunk(config!, 0, Int16List.fromList(List.filled(320, amplitude))),
    );
  }

  @override
  Future<void> stop() async {}
}

void main() {
  late Directory dir;
  late ReadingStore store;
  late String dbPath;
  late FakeClock clock;
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('storyleaf-test');
    dbPath = '${dir.path}/test.db';
    store = await ReadingStore.open(databaseFactoryFfi, dbPath);
    clock = FakeClock();
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  test(
    'SQLite persistence and revision history, day/book/profile isolation',
    () async {
      await store.addFacts([
        fact(1, '2026-01-01'),
        fact(1, '2026-01-01'),
        fact(1, '2026-01-02'),
      ]);
      await store.saveBookmark('a', 'b', 99);
      await store.close();
      store = await ReadingStore.open(databaseFactoryFfi, dbPath);
      expect(await store.bookmark('a', 'b'), 99);
      expect((await store.facts('a', 'b')).length, 2);
      expect(await store.facts('other', 'b'), isEmpty);
      expect(await store.facts('a', 'other'), isEmpty);
      final p = DailyPlan(
        id: 'p',
        profile: 'a',
        edition: 'b',
        date: '2026-01-01',
        revision: 1,
        amount: 3,
        range: const WordRange(1, 4),
        unit: GoalUnit.words,
        created: clock.now(),
      );
      await store.assign(p);
      await store.assign(
        DailyPlan(
          id: 'p2',
          profile: 'a',
          edition: 'other',
          date: p.date,
          revision: 1,
          amount: 2,
          range: const WordRange(0, 2),
          unit: GoalUnit.words,
          created: clock.now(),
        ),
      );
      expect((await store.currentPlan('a', p.date))!.edition, 'other');
      expect(
        (await store.plans('a'))
            .where((x) => x.status == PlanStatus.replaced)
            .length,
        1,
      );
      expect(await store.currentPlan('a', '2026-01-02'), isNull);
    },
  );
  test(
    '120+100+80 through controller, persisted restart then 150 beyond goal',
    () async {
      final book = bookOf(500), profile = const Profile('a', 'Alex');
      final plan = DailyPlan(
        id: 'p',
        profile: 'a',
        edition: 'b',
        date: LocalDay.at(clock.now()).date,
        revision: 1,
        amount: 300,
        range: const WordRange(0, 300),
        unit: GoalUnit.words,
        created: clock.now(),
      );
      await store.assign(plan);
      ReadingSessionController ctl() => ReadingSessionController(
        store: store,
        recognizer: ScriptedRecognizer(),
        aligner: ScriptedAligner(),
        book: book,
        profile: profile,
        clock: clock,
        onChanged: () {},
        policy: const ReferenceCompletionPolicy(),
      );
      var c = ctl();
      await c.start(const WordRange(0, 60));
      await runDemo(c, '120', const WordRange(0, 60));
      expect(Coverage(await store.facts('a', 'b')).words.length, 120);
      await c.finish();
      await store.close();
      store = await ReadingStore.open(databaseFactoryFfi, dbPath);
      clock.value = clock.value.add(const Duration(hours: 1));
      c = ctl();
      await c.start(const WordRange(0, 60));
      await runDemo(c, '100', const WordRange(0, 60));
      expect(Coverage(await store.facts('a', 'b')).words.length, 220);
      await runDemo(c, '80', const WordRange(0, 60));
      expect(
        (await store.currentPlan('a', plan.date))!.status,
        PlanStatus.completed,
      );
      await runDemo(c, 'extra', const WordRange(0, 60));
      expect(Coverage(await store.facts('a', 'b')).words.length, 450);
      await c.finish();
    },
  );
  test('partial, final duplicate, cancel and late events', () async {
    final c = ReadingSessionController(
      store: store,
      recognizer: ScriptedRecognizer(),
      aligner: ScriptedAligner(),
      book: bookOf(20),
      profile: const Profile('a', 'A'),
      clock: clock,
      onChanged: () {},
    );
    await c.start(const WordRange(0, 20));
    final cfg = c.configuration!;
    final partial = RecognitionUpdate(
      cfg,
      'u',
      0,
      false,
      const SampleInterval(0, 320),
      const [RecognizedToken('1')],
    );
    await c.acceptRecognition(partial);
    expect(await store.facts('a', 'b'), isEmpty);
    expect(c.provisional, {1});
    final event = RecognitionUpdate(
      cfg,
      'u',
      1,
      true,
      const SampleInterval(0, 320),
      const [RecognizedToken('2')],
    );
    await c.acceptRecognition(event);
    await c.acceptRecognition(event);
    expect((await store.facts('a', 'b')).length, 1);
    await c.cancel();
    await c.acceptRecognition(
      RecognitionUpdate(
        cfg,
        'late',
        0,
        true,
        const SampleInterval(320, 640),
        const [RecognizedToken('3')],
      ),
    );
    expect((await store.facts('a', 'b')).length, 1);
  });
  test('unavailable engine does not create any facts', () async {
    final c = ReadingSessionController(
      store: store,
      recognizer: UnavailableRecognizer(),
      aligner: UnavailableAligner(),
      book: bookOf(10),
      profile: const Profile('a', 'A'),
      clock: clock,
      onChanged: () {},
    );
    expect((await c.availability()).ready, isFalse);
    await expectLater(c.start(const WordRange(0, 10)), throwsStateError);
    expect(await store.facts('a', 'b'), isEmpty);
  });
  test('PIN succeeds only when correct and rate limits attempts', () async {
    final p = ParentPin(store, clock);
    await p.create('1234');
    expect(await p.verify('1234'), isTrue);
    for (var i = 0; i < 5; i++) {
      expect(await p.verify('5678'), isFalse);
    }
    expect(await p.verify('1234'), isFalse);
    clock.value = clock.value.add(const Duration(seconds: 31));
    expect(await p.verify('1234'), isTrue);
  });

  test('late voice verdict changes qualified and error coverage without inventing text', () async {
    final b = bookOf(10);
    final plan = DailyPlan(
      id: 'voice-plan',
      profile: 'a',
      edition: 'b',
      date: LocalDay.at(clock.now()).date,
      revision: 1,
      amount: 10,
      range: const WordRange(0, 10),
      unit: GoalUnit.words,
      voiceRequired: true,
      created: clock.now(),
    );
    await store.assign(plan);
    final c = ReadingSessionController(
      store: store,
      recognizer: ScriptedRecognizer(),
      aligner: ScriptedAligner(),
      book: b,
      profile: const Profile('a', 'A', voiceRequired: true),
      clock: clock,
      onChanged: () {},
      policy: const ReferenceCompletionPolicy(),
    );
    await c.start(const WordRange(0, 10));
    final cfg = c.configuration!;
    final samples = const SampleInterval(0, 3200);
    await c.acceptRecognition(
      RecognitionUpdate(cfg, 'first', 0, true, samples, [
        const RecognizedToken('error:0'),
        for (var n = 1; n < 10; n++) RecognizedToken('$n'),
      ]),
    );
    var cv = Coverage(await store.facts('a', 'b'));
    expect(cv.words.length, 9);
    expect(cv.errors, isEmpty);
    expect(cv.qualified, isEmpty);
    await c.acceptVoice(
      SpeakerInterval(cfg, samples, 0, true, VoiceStatus.mismatched),
    );
    cv = Coverage(await store.facts('a', 'b'));
    expect(cv.words.length, 9);
    expect(cv.errors, isEmpty);
    await c.acceptVoice(
      SpeakerInterval(cfg, samples, 1, true, VoiceStatus.matched),
    );
    cv = Coverage(await store.facts('a', 'b'));
    expect(cv.words.length, 9);
    expect(cv.errors, {0});
    expect(cv.qualified.length, 9);
    final second = const SampleInterval(3200, 6400);
    await c.acceptRecognition(
      RecognitionUpdate(cfg, 'corrected', 0, true, second, const [
        RecognizedToken('0'),
      ]),
    );
    expect(
      (await store.currentPlan('a', plan.date))!.status,
      PlanStatus.active,
    );
    await c.acceptVoice(
      SpeakerInterval(cfg, second, 0, true, VoiceStatus.matched),
    );
    expect(
      (await store.currentPlan('a', plan.date))!.status,
      PlanStatus.completed,
    );
    expect(Coverage(await store.facts('a', 'b')).errors, {0});
    await c.finish();
    expect((await store.sessions('a')).single['status'], 'finished');
  });
  test('sample clock splits midnight and ignores processing day', () async {
    clock.value = DateTime(2026, 1, 1, 23, 59, 59);
    final c = ReadingSessionController(
      store: store,
      recognizer: ScriptedRecognizer(),
      aligner: ScriptedAligner(),
      book: bookOf(20),
      profile: const Profile('a', 'A'),
      clock: clock,
      onChanged: () {},
    );
    await c.start(const WordRange(0, 20));
    final cfg = c.configuration!;
    clock.value = DateTime(2026, 1, 2, 12);
    await c.acceptRecognition(
      RecognitionUpdate(
        cfg,
        'before',
        0,
        true,
        const SampleInterval(0, 320),
        const [RecognizedToken('1')],
      ),
    );
    await c.acceptRecognition(
      RecognitionUpdate(
        cfg,
        'after',
        0,
        true,
        const SampleInterval(32000, 32320),
        const [RecognizedToken('2')],
      ),
    );
    expect(Coverage(await store.facts('a', 'b', day: '2026-01-01')).words, {1});
    expect(Coverage(await store.facts('a', 'b', day: '2026-01-02')).words, {2});
    await c.cancel();
    expect((await store.sessions('a')).single['status'], 'interrupted');
  });
  test(
    'manual confirmation does not create facts and reset erases all scopes',
    () async {
      final p = DailyPlan(
        id: 'manual',
        profile: 'a',
        edition: 'b',
        date: '2026-01-01',
        revision: 1,
        amount: 10,
        range: const WordRange(0, 10),
        unit: GoalUnit.words,
        created: clock.now(),
      );
      await store.assign(p);
      await store.updatePlan(
        p.change(
          status: PlanStatus.completed,
          kind: CompletionKind.parent,
          completed: clock.now(),
        ),
      );
      expect(await store.facts('a', 'b'), isEmpty);
      expect(await store.measuredDays('a', 'b'), isEmpty);
      expect(
        (await store.currentPlan('a', p.date))!.kind,
        CompletionKind.parent,
      );
      await store.saveProfile(const Profile('a', 'Alex'));
      await store.saveBookmark('a', 'b', 9);
      await store.erase();
      expect(await store.profile(), isNull);
      expect(await store.plans('a'), isEmpty);
      expect(await store.bookmark('a', 'b'), 0);
    },
  );

  test(
    'synthetic PCM source has an explicit gap on shared sample clock',
    () async {
      final cfg = const AudioConfig('synthetic', 2);
      final stream = await SyntheticAudioSource(
        frames: 4,
        gapAt: 1,
      ).start(cfg).toList();
      expect(stream.map((x) => x.startSample), [0, 320, 640, 960]);
      expect(stream.map((x) => x.endSample), [320, 640, 960, 1280]);
      expect(stream[1].gap, isTrue);
      expect(stream[1].pcm, isEmpty);
      expect(stream.every((x) => x.config.sessionId == 'synthetic'), isTrue);
    },
  );
  test('microphone level follows PCM, settles in silence and never creates coverage', () async {
    final c = ReadingSessionController(
      store: store,
      recognizer: ScriptedRecognizer(),
      aligner: ScriptedAligner(),
      book: bookOf(50),
      profile: const Profile('a', 'Alex'),
      clock: clock,
      onChanged: () {},
    );
    final source = TestAudio();
    await c.start(const WordRange(0, 20), audio: source);
    expect(c.listening, isFalse);
    source.send(12000);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.listening, isTrue);
    expect(c.microphoneLevel, greaterThan(.5));
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(c.microphoneLevel, 0);
    expect(await store.facts('a', 'b'), isEmpty);
    await c.finish();
    expect(c.listening, isFalse);
    await source.chunks.close();
  });
  test('SQLite plan mode snapshot and migration preserve data', () async {
    await store.close();
    final old = await databaseFactoryFfi.openDatabase(dbPath);
    // Simulate the origin project's v2 plan schema without the new mode column.
    await old.execute('ALTER TABLE plans DROP COLUMN voice_required');
    await old.execute('PRAGMA user_version=2');
    await old.close();
    store = await ReadingStore.open(databaseFactoryFfi, dbPath);
    final p = DailyPlan(
      id: 'voice',
      profile: 'a',
      edition: 'b',
      date: '2026-01-01',
      revision: 1,
      amount: 10,
      range: const WordRange(0, 10),
      unit: GoalUnit.words,
      created: clock.now(),
      voiceRequired: true,
    );
    await store.assign(p);
    expect((await store.currentPlan('a', p.date))!.voiceRequired, isTrue);
    await store.markMeasured('a', 'b', p.date);
    await store.markPartial('a', 'b', p.date);
    await store.markMeasured('a', 'b', p.date);
    expect((await store.measurements('a', 'b'))[p.date], Measurement.partial);
    expect(await store.measuredDays('a', 'b'), {p.date});
  });
}
