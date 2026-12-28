import 'dart:io';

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
}
