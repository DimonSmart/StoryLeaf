import 'dart:async';
import 'dart:typed_data';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';

const _ready = EngineAvailability(Availability.ready);

class ScriptedRecognizer implements SpeechRecognizer {
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      _ready;
  @override
  Future<SpeechSession> open(AudioConfig config, BookLanguage language) async =>
      _ScriptedSpeechSession();
}

class _ScriptedSpeechSession implements SpeechSession {
  final _updates = StreamController<RecognitionUpdate>.broadcast();
  @override
  Stream<RecognitionUpdate> get updates => _updates.stream;
  @override
  Future<void> accept(AudioChunk chunk) async {}
  @override
  Future<void> finish() => _updates.close();
  @override
  Future<void> cancel() => _updates.close();
}

/// Explicit demo evidence markers, not an actual ASR or alignment algorithm.
/// The synthetic token contains a word-index and optional error marker.
class ScriptedAligner implements ReadingAligner {
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      _ready;
  @override
  Future<AlignmentSession> open(AlignmentConfig config) async =>
      _ScriptedAlignment();
}

class _ScriptedAlignment implements AlignmentSession {
  @override
  Future<AlignmentUpdate> apply(RecognitionUpdate u) async {
    final ids = u.tokens
        .map((t) => int.tryParse(t.text.replaceFirst('error:', '')))
        .whereType<int>()
        .toList();
    return AlignmentUpdate(
      position: ids.isEmpty ? null : ids.last,
      provisional: u.isFinal ? {} : ids.toSet(),
      facts: u.isFinal
          ? [
              for (final (i, t) in u.tokens.indexed)
                if (int.tryParse(t.text.replaceFirst('error:', '')) != null)
                  AlignmentFact(
                    '${u.utterance}:$i',
                    int.parse(t.text.replaceFirst('error:', '')),
                    t.interval ?? u.interval,
                    t.text.startsWith('error:')
                        ? WordMatch.unresolved
                        : WordMatch.confirmed,
                    error: t.text.startsWith('error:'),
                  ),
            ]
          : [],
    );
  }

  @override
  void setVisibleRange(WordRange range) {}
  @override
  Future<AlignmentUpdate> finish() async => const AlignmentUpdate();
  @override
  Future<void> cancel() async {}
}

class ScriptedEnrollment implements VoiceEnrollment {
  @override
  Future<EngineAvailability> checkAvailability() async => _ready;
  @override
  Future<EnrollmentSession> open(AudioConfig config) async => _DemoEnrollment();
}

class _DemoEnrollment implements EnrollmentSession {
  @override
  Stream<EnrollmentProgress> get updates => Stream.fromIterable(const [
    EnrollmentProgress(Duration(seconds: 15), 'synthetic'),
    EnrollmentProgress(Duration(seconds: 30), 'ready'),
  ]);
  @override
  Future<void> accept(AudioChunk chunk) async {}
  @override
  Future<VoiceTemplate> finish() async => VoiceTemplate(
    'demo-only',
    '1',
    DateTime.now().toUtc(),
    Uint8List.fromList([1, 2, 3]),
  );
  @override
  Future<void> cancel() async {}
}

class ScriptedVerifier implements SpeakerVerifier {
  @override
  Future<EngineAvailability> checkAvailability(VoiceTemplate template) async =>
      template.modelId == 'demo-only'
      ? _ready
      : const EngineAvailability(Availability.incompatibleTemplate);
  @override
  Future<SpeakerSession> open(
    AudioConfig config,
    VoiceTemplate template,
  ) async => _DemoSpeaker();
}

class _DemoSpeaker implements SpeakerSession {
  @override
  Stream<SpeakerInterval> get updates => const Stream.empty();
  @override
  Future<void> accept(AudioChunk chunk) async {}
  @override
  Future<void> finish() async {}
  @override
  Future<void> cancel() async {}
}

/// Finite PCM fixture, no real microphone, deterministic shared sample clock.
class SyntheticAudioSource implements AudioSource {
  final int frames;
  final int? gapAt;
  bool _running = false;
  SyntheticAudioSource({this.frames = 6, this.gapAt});
  @override
  Stream<AudioChunk> start(AudioConfig config) async* {
    if (_running) throw StateError('Already running');
    _running = true;
    final size = config.sampleRate ~/ 50;
    try {
      for (var i = 0; i < frames && _running; i++) {
        yield AudioChunk(
          config,
          i * size,
          i == gapAt ? Int16List(0) : Int16List(size),
          gap: i == gapAt,
          lostSamples: i == gapAt ? size : null,
        );
      }
    } finally {
      _running = false;
    }
  }

  @override
  Future<void> stop() async {
    _running = false;
  }
}
