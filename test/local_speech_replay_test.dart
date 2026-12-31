import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:storyleaf/application/reading_session.dart';
import 'package:storyleaf/domain/book.dart';
import 'package:storyleaf/domain/local_alignment.dart';
import 'package:storyleaf/domain/reading.dart';
import 'package:storyleaf/domain/speech.dart';
import 'package:storyleaf/infrastructure/parakeet_recognizer.dart';
import 'package:storyleaf/infrastructure/store.dart';

import 'local_alignment_test.dart' show fixtureBook;

// Only the explicitly public-consented Speech Lab samples are used. Replay the
// same PCM frames as the microphone; no fixture audio is part of the app.
class _ReplayAudio implements AudioSource {
  final Int16List samples;
  final done = Completer<void>();
  bool active = false;
  _ReplayAudio(this.samples);
  @override
  Stream<AudioChunk> start(AudioConfig config) async* {
    active = true;
    try {
      for (var start = 0; start < samples.length && active; start += 320) {
        final end = min(start + 320, samples.length);
        yield AudioChunk(
          config,
          start,
          Int16List.sublistView(samples, start, end),
        );
        // 2x real-time input on desktop; don't overrun the bounded queue.
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    } finally {
      if (!done.isCompleted) done.complete();
      active = false;
    }
  }

  @override
  Future<void> stop() async {
    active = false;
  }
}

Future<Int16List> _decode(String name) async {
  final result = await Process.run('ffmpeg', [
    '-nostdin',
    '-v',
    'error',
    '-i',
    'experiments/speech-lab/recordings/tom-sawyer-en-001/$name',
    '-f',
    's16le',
    '-ac',
    '1',
    '-ar',
    '16000',
    'pipe:1',
  ], stdoutEncoding: null);
  if (result.exitCode != 0)
    throw StateError('FFmpeg could not decode the fixture');
  final bytes = Uint8List.fromList((result.stdout as List).cast<int>());
  final data = ByteData.sublistView(bytes);
  return Int16List.fromList([
    for (var i = 0; i < bytes.length; i += 2) data.getInt16(i, Endian.little),
  ]);
}

void main() {
  final modelDir = Platform.environment['STORYLEAF_MODEL_DIR'];
  final libraryDir = Platform.environment['STORYLEAF_SHERPA_LIB_DIR'];
  final enabled = Platform.environment['STORYLEAF_REAL_ASR'] == '1';
  test(
    'Native Parakeet adapter replay: complete both real takes, reject physical omissions',
    () async {
      expect(
        modelDir,
        isNotNull,
        reason: 'Set STORYLEAF_MODEL_DIR to the verified extracted model',
      );
      final recognizer = ParakeetRecognizer(
        modelDir!,
        nativeLibraryDirectory: libraryDir,
      );
      expect(
        (await recognizer.checkAvailability(BookLanguage.en)).ready,
        isTrue,
      );
      expect(
        (await recognizer.checkAvailability(BookLanguage.ru)).ready,
        isFalse,
      );
      final book = fixtureBook(
        File('experiments/speech-lab/fixtures/tom-sawyer-en-001.txt')
            .readAsStringSync(),
      );
      final first = await _decode('Mike-01-natural.mp3');
      final second = await _decode('Mike-02-natural.mp3');
      final middle = Int16List(
        first.length -
            (first.length * .6).floor() +
            (first.length * .4).floor(),
      );
      final a = (first.length * .4).floor(), b = (first.length * .6).floor();
      middle.setRange(0, a, first);
      middle.setRange(a, middle.length, first, b);
      final cases = [
        ('take1', first, true),
        ('take2', second, true),
        (
          'prefix75',
          Int16List.sublistView(first, 0, (first.length * .75).floor()),
          false,
        ),
        ('middle20', middle, false),
      ];
      sqfliteFfiInit();
      for (final (name, samples, complete) in cases) {
        final clock = SystemClock();
        final date = LocalDay.at(clock.now()).date;
        final store = await ReadingStore.open(
          databaseFactoryFfi,
          inMemoryDatabasePath,
        );
        const profile = Profile('speaker', 'Public fixture');
        final range = WordRange(0, book.words.length);
        await store.assign(
          DailyPlan(
            id: 'plan',
            profile: profile.id,
            edition: book.id,
            date: date,
            revision: 1,
            amount: range.length,
            range: range,
            unit: GoalUnit.words,
            created: clock.now(),
          ),
        );
        final audio = _ReplayAudio(samples);
        var sawPartial = false;
        final elapsed = Stopwatch()..start();
        int? captureStarted, firstPartial, previousPartial;
        var maximumPartialInterval = 0, revisions = 0;
        String? previousSignature;
        late ReadingSessionController controller;
        controller = ReadingSessionController(
          store: store,
          recognizer: recognizer,
          aligner: const LocalReadingAligner(),
          book: book,
          profile: profile,
          clock: clock,
          policy: const LocalTextCompletionPolicy(),
          onChanged: () {
            if (controller.provisional.isEmpty) return;
            sawPartial = true;
            final signature = (controller.provisional.toList()..sort()).join(
              ',',
            );
            if (signature == previousSignature) return;
            previousSignature = signature;
            revisions++;
            final now = elapsed.elapsedMilliseconds;
            firstPartial ??= now;
            if (previousPartial != null)
              maximumPartialInterval = max(
                maximumPartialInterval,
                now - previousPartial!,
              );
            previousPartial = now;
          },
        );
        try {
          await controller.start(range, audio: audio);
          captureStarted = elapsed.elapsedMilliseconds;
          await audio.done.future;
          final stopStarted = elapsed.elapsedMilliseconds;
          await controller.finish();
          final stopMilliseconds = elapsed.elapsedMilliseconds - stopStarted;
          final c = Coverage(await store.facts(profile.id, book.id));
          final plan = (await store.currentPlan(profile.id, date))!;
          final gap = ReferenceCompletionPolicy.maxGap(range, c.words);
          // Aggregate only, not a purported gold error transcription.
          print(
            '$name audio=${(samples.length / 16000).toStringAsFixed(2)}s elapsed=${(elapsed.elapsedMilliseconds / 1000).toStringAsFixed(2)}s matched=${c.words.length}/${range.length} affected=${c.errors.length} gap=$gap provisional=$sawPartial revisions=$revisions firstPartialMs=${firstPartial == null ? null : firstPartial! - captureStarted!} maxPartialIntervalMs=$maximumPartialInterval stopMs=$stopMilliseconds completed=${plan.status == PlanStatus.completed}',
          );
          expect(controller.error, isNull, reason: name);
          expect(
            sawPartial,
            isTrue,
            reason: '$name must display provisional progress',
          );
          expect(plan.status == PlanStatus.completed, complete, reason: name);
          expect(c.words.length, lessThanOrEqualTo(range.length));
          if (complete)
            expect(
              c.errors,
              isNotEmpty,
              reason: 'Minor deviations affect quality',
            );
        } finally {
          await controller.cancel();
          await store.close();
        }
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
