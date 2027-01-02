import 'dart:async';
import 'dart:math';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';
import '../infrastructure/store.dart';

/// The sole product path for turning final alignment facts into durable evidence.
/// No recognition/voice adapter may modify a repository directly.
class ReadingSessionController {
  final ReadingStore store;
  final SpeechRecognizer recognizer;
  final ReadingAligner aligner;
  final CompletionPolicy? policy;
  final SpeakerVerifier? verifier;
  final VoiceTemplate? voiceTemplate;
  final Clock clock;
  final BookEdition book;
  final Profile profile;
  final void Function() onChanged;
  final Future<void> Function(int)? onReadingPositionChanged;
  ReadingSessionController({
    required this.store,
    required this.recognizer,
    required this.aligner,
    required this.book,
    required this.profile,
    required this.clock,
    required this.onChanged,
    this.onReadingPositionChanged,
    this.policy,
    this.verifier,
    this.voiceTemplate,
  });
  AudioConfig? _config;
  AlignmentSession? _alignment;
  SpeechSession? _speech;
  SpeakerSession? _speaker;
  StreamSubscription<SpeakerInterval>? _speakerUpdates;
  bool _voiceUnavailable = false;
  int _audioQueued = 0;
  final _gaps = <SampleInterval>[];
  StreamSubscription<RecognitionUpdate>? _recognition;
  StreamSubscription<AudioChunk>? _audio;
  AudioSource? _source;
  DateTime? _startedAt;
  int _captureOffset = 0;
  bool _active = false;
  bool _finishing = false;
  Future<void> _queue = Future.value();
  int _generation = 0;
  bool get active => _active;
  final _levelClock = Stopwatch();
  double _pcmLevel = 0;
  bool _receivingAudio = false;
  bool get listening => active && _receivingAudio;
  // Only for the visual microphone indicator; not recognition or evidence.
  double get microphoneLevel =>
      listening && _levelClock.elapsedMilliseconds < 250 ? _pcmLevel : 0;
  void _updateAudioLevel(AudioChunk chunk) {
    if (chunk.gap || chunk.pcm.isEmpty) return;
    if (!_receivingAudio) {
      _receivingAudio = true;
      onChanged();
    }
    if (_levelClock.isRunning && _levelClock.elapsedMilliseconds < 80) return;
    var squares = 0.0;
    for (final sample in chunk.pcm) {
      final normalized = sample / 32768.0;
      squares += normalized * normalized;
    }
    final rms = sqrt(squares / chunk.pcm.length);
    final target = ((rms - .012) * 6).clamp(0.0, 1.0);
    _pcmLevel = _pcmLevel * .28 + target * .72;
    _levelClock
      ..reset()
      ..start();
  }

  Set<int> provisional = {};
  int? position;
  late WordRange _visible;
  late int _nextWord;
  String? error;
  final _revisions = <String, int>{};
  final _finalized = <String>{};
  final _facts = <String, AlignmentFact>{};
  final _voice = <SpeakerInterval>[];
  Future<EngineAvailability> availability() async {
    final speech = await recognizer.checkAvailability(book.language);
    return speech.ready ? aligner.checkAvailability(book.language) : speech;
  }

  Future<void> start(
    WordRange visible, {
    AudioSource? audio,
    bool Function()? stillWanted,
  }) async {
    if (_active) return;
    if (!(await availability()).ready) {
      throw StateError('Recognition unavailable');
    }
    _generation++;
    _visible = visible;
    _nextWord = visible.start;
    _finishing = false;
    _audioQueued = 0;
    _pcmLevel = 0;
    _receivingAudio = false;
    _levelClock.stop();
    _levelClock.reset();
    _gaps.clear();
    _voiceUnavailable = false;
    final now = clock.now();
    _startedAt = now.toUtc();
    _captureOffset = now.toLocal().timeZoneOffset.inMinutes;
    final cfg = AudioConfig(
      '${profile.id}:${book.id}:${now.microsecondsSinceEpoch}:${Random.secure().nextInt(1 << 32)}',
      _generation,
    );
    _config = cfg;
    _revisions.clear();
    _finalized.clear();
    _facts.clear();
    _voice.clear();
    provisional = {};
    error = null;
    _alignment = await aligner.open(AlignmentConfig(cfg, book, visible));
    try {
      _speech = await recognizer.open(cfg, book.language);
    } catch (_) {
      await _alignment?.cancel();
      rethrow;
    }
    if (profile.voiceRequired && verifier != null) {
      final template = voiceTemplate;
      if (template != null &&
          (await verifier!.checkAvailability(template)).ready) {
        _speaker = await verifier!.open(cfg, template);
      } else {
        _voiceUnavailable = true;
      }
    }
    if (stillWanted?.call() == false) {
      await _speech?.cancel();
      await _speaker?.cancel();
      await _alignment?.cancel();
      return;
    }
    try {
      await store.startSession(cfg.sessionId, profile.id, book.id, now);
      await store.markMeasured(profile.id, book.id, LocalDay.at(now).date);
    } catch (_) {
      await _speech?.cancel();
      await _speaker?.cancel();
      await _alignment?.cancel();
      rethrow;
    }
    _active = true;
    // Opening the database/model can take time. Never start a microphone
    // after a stop or lifecycle transition while the engine was preparing.
    if (stillWanted?.call() == false) {
      await cancel();
      return;
    }
    _speakerUpdates = _speaker?.updates.listen(
      (v) {
        unawaited(acceptVoice(v));
      },
      onError: (Object e) {
        _voiceUnavailable = true;
        onChanged();
      },
    );

    _recognition = _speech!.updates.listen((u) {
      unawaited(_schedule(() => _apply(u)));
    }, onError: (Object e) => unawaited(_interrupt('Recognition interrupted')));
    if (audio != null) {
      _source = audio;
      _audio = audio.start(cfg).listen(
        (chunk) {
          // Bound the number of queued PCM chunks. Dropped samples are
          // explicit gaps and therefore not eligible for evidence.
          if (!_valid(chunk.config)) return;
          _updateAudioLevel(chunk);
          if (chunk.gap || _audioQueued >= 64) {
            _gaps.add(SampleInterval(chunk.startSample, chunk.endSample));
            return;
          }
          _audioQueued++;
          unawaited(
            _schedule(() async {
              try {
                if (_valid(chunk.config)) {
                  await _speech!.accept(chunk);
                  await _speaker?.accept(chunk);
                }
              } finally {
                _audioQueued--;
              }
            }),
          );
        },
        onError: (Object e) => unawaited(_interrupt('Microphone interrupted')),
      );
    }
    onChanged();
  }

  Future<void> _schedule(Future<void> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.catchError((Object e) {
      unawaited(_interrupt('Reading interrupted'));
    });
    return _queue;
  }

  Future<void> _interrupt(String message) async {
    error = message;
    onChanged();
    try {
      await cancel();
    } catch (_) {
      // Preserve the interrupted state even if the repository cannot record it.
      onChanged();
    }
  }

  bool _valid(AudioConfig c) =>
      _active &&
      _config?.sessionId == c.sessionId &&
      c.generation == _generation;

  /// Synthetic or future real engine updates go through the same admission and finalization.
  Future<void> acceptRecognition(RecognitionUpdate u) =>
      _schedule(() => _apply(u));
  Future<void> _apply(RecognitionUpdate u) async {
    if (!_valid(u.config) ||
        _finalized.contains(u.utterance) ||
        u.revision <= (_revisions[u.utterance] ?? -1)) {
      return;
    }
    _revisions[u.utterance] = u.revision;
    final update = await _alignment!.apply(u);
    if (!_valid(u.config)) return;
    if (u.isFinal) _finalized.add(u.utterance);
    position = update.position;
    provisional = update.provisional;
    if (u.isFinal) await _persistReading(update.facts);
    onChanged();
  }

  Future<void> acceptVoice(SpeakerInterval interval) => _schedule(() async {
    if (!_valid(interval.config) || !interval.isFinal) return;
    final same = _voice.indexWhere(
      (v) =>
          v.interval.start == interval.interval.start &&
          v.interval.end == interval.interval.end,
    );
    if (same >= 0) {
      if (_voice[same].revision >= interval.revision) return;
      _voice.removeAt(same);
    }
    _voice.add(interval);
    await _persist(_facts.values);
    onChanged();
  });
  VoiceStatus _voiceFor(SampleInterval time) {
    if (!profile.voiceRequired) return VoiceStatus.notRequested;
    if (_voiceUnavailable) return VoiceStatus.unavailable;
    final overlaps = _voice.where((v) => v.interval.overlaps(time)).toList();
    if (overlaps.any((v) => v.status == VoiceStatus.mismatched)) {
      return VoiceStatus.mismatched;
    }
    if (overlaps.any((v) => v.status != VoiceStatus.matched)) {
      return VoiceStatus.uncertain;
    }
    if (overlaps.any((v) => v.interval.covers(time))) {
      return VoiceStatus.matched;
    }
    return VoiceStatus.pending;
  }

  /// Only durable accepted recognition advances the continuation bookmark.
  /// A delayed final from an earlier page must not undo manual navigation.
  Future<void> _persistReading(Iterable<AlignmentFact> facts) async {
    final evidence = await _persist(facts);
    if (!_active) return;
    var next = _nextWord;
    for (final fact in evidence) {
      if (fact.accepted && _visible.contains(fact.word)) {
        next = max(next, fact.word + 1);
      }
    }
    next = min(next, book.words.length - 1);
    if (next != _nextWord) {
      _nextWord = next;
      await onReadingPositionChanged?.call(next);
    }
  }

  Future<List<WordEvidence>> _persist(Iterable<AlignmentFact> facts) async {
    final copied = facts.toList();
    final converted = <WordEvidence>[];
    final days = <String>{};
    for (final f in copied) {
      if (f.word < 0 ||
          f.word >= book.words.length ||
          _gaps.any((gap) => gap.overlaps(f.interval))) {
        continue;
      }
      _facts[f.id] = f;
      final capture = _startedAt!.add(
        Duration(microseconds: f.interval.start * 1000000 ~/ 16000),
      );
      final day = LocalDay.fromUtcOffset(capture, _captureOffset);
      days.add(day.date);
      converted.add(
        WordEvidence(
          id: '${_config!.sessionId}:${f.id}',
          profile: profile.id,
          edition: book.id,
          session: _config!.sessionId,
          word: f.word,
          startSample: f.interval.start,
          endSample: f.interval.end,
          day: day,
          match: f.match,
          voice: _voiceFor(f.interval),
          error: f.error,
        ),
      );
    }
    await store.addFacts(converted);
    for (final day in days) {
      await evaluatePlan(day);
    }
    return converted;
  }

  Future<void> evaluatePlan(String day) async {
    final p = await store.currentPlan(profile.id, day);
    if (p == null ||
        p.edition != book.id ||
        p.status != PlanStatus.active ||
        policy == null) {
      return;
    }
    final coverage = Coverage(await store.facts(profile.id, book.id, day: day));
    if (policy!.evaluate(
          CompletionInput(
            book,
            p.range,
            coverage,
            voiceRequired: p.voiceRequired,
            available: true,
          ),
        ) ==
        CompletionDecision.reached) {
      await store.updatePlan(
        p.change(
          status: PlanStatus.completed,
          kind: p.voiceRequired
              ? CompletionKind.automatic
              : CompletionKind.textOnly,
          completed: clock.now().toUtc(),
        ),
      );
    }
  }

  void setVisibleRange(WordRange range) {
    _visible = range;
    _nextWord = range.start;
    if (!_finishing) _alignment?.setVisibleRange(range);
  }

  Future<void> finish() async {
    if (!_active || _finishing) return;
    _finishing = true;
    _receivingAudio = false;
    onChanged();
    await _source?.stop();
    await _audio?.cancel();
    await _queue;
    if (!_active) return;
    await _speech?.finish();
    await _speaker?.finish();
    await _queue;
    if (!_active) return;
    final finalUpdate = await _alignment!.finish();
    await _persistReading(finalUpdate.facts);
    await _recognition?.cancel();
    await _speakerUpdates?.cancel();
    if (_gaps.isNotEmpty)
      await store.markPartial(
        profile.id,
        book.id,
        LocalDay.fromUtcOffset(_startedAt!, _captureOffset).date,
      );
    await store.endSession(_config!.sessionId, clock.now(), cancelled: false);
    _active = false;
    provisional = {};
    onChanged();
  }

  Future<void> cancel() async {
    if (!_active) return;
    _active = false;
    _generation++;
    try {
      await _audio?.cancel();
      await _source?.stop();
    } catch (_) {
      error ??= 'Microphone interrupted';
    }
    await _recognition?.cancel();
    await _speech?.cancel();
    await _speakerUpdates?.cancel();
    await _speaker?.cancel();
    await _alignment?.cancel();
    await store.markPartial(
      profile.id,
      book.id,
      LocalDay.fromUtcOffset(_startedAt!, _captureOffset).date,
    );
    await store.endSession(_config!.sessionId, clock.now(), cancelled: true);
    provisional = {};
    onChanged();
  }

  AudioConfig? get configuration => _config;
}
