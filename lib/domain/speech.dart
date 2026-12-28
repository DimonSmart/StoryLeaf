import 'dart:typed_data';

import 'book.dart';
import 'reading.dart';

enum Availability {
  ready,
  unavailable,
  unsupportedLanguage,
  incompatibleTemplate,
  error,
}

class EngineAvailability {
  final Availability state;
  final String reason;
  const EngineAvailability(this.state, [this.reason = '']);
  bool get ready => state == Availability.ready;
}

class AudioConfig {
  final String sessionId;
  final int generation, sampleRate;
  const AudioConfig(this.sessionId, this.generation, {this.sampleRate = 16000});
}

class AudioChunk {
  final AudioConfig config;
  final int startSample;
  final Int16List pcm;
  final bool gap;
  final int? lostSamples;
  const AudioChunk(
    this.config,
    this.startSample,
    this.pcm, {
    this.gap = false,
    this.lostSamples,
  });
  int get sampleCount => gap ? (lostSamples ?? pcm.length) : pcm.length;
  int get endSample => startSample + sampleCount;
}

abstract interface class AudioSource {
  Stream<AudioChunk> start(AudioConfig config);
  Future<void> stop();
}

class SampleInterval {
  final int start, end;
  const SampleInterval(this.start, this.end);
  bool overlaps(SampleInterval other) => start < other.end && end > other.start;
  bool covers(SampleInterval other) => start <= other.start && end >= other.end;
}

class RecognizedToken {
  final String text;
  final SampleInterval? interval;
  final double? confidence;
  const RecognizedToken(this.text, {this.interval, this.confidence});
}

class RecognitionUpdate {
  final AudioConfig config;
  final String utterance;
  final int revision;
  final bool isFinal;
  final SampleInterval interval;
  final List<RecognizedToken> tokens;
  const RecognitionUpdate(
    this.config,
    this.utterance,
    this.revision,
    this.isFinal,
    this.interval,
    this.tokens,
  );
}

abstract interface class SpeechRecognizer {
  Future<EngineAvailability> checkAvailability(BookLanguage language);
  Future<SpeechSession> open(AudioConfig config, BookLanguage language);
}

abstract interface class SpeechSession {
  Stream<RecognitionUpdate> get updates;
  Future<void> accept(AudioChunk chunk);
  Future<void> finish();
  Future<void> cancel();
}

class AlignmentConfig {
  final AudioConfig audio;
  final BookEdition book;
  final WordRange visibleRange;
  const AlignmentConfig(this.audio, this.book, this.visibleRange);
}

class AlignmentFact {
  final String id;
  final int word;
  final SampleInterval interval;
  final WordMatch match;
  final bool error;
  const AlignmentFact(
    this.id,
    this.word,
    this.interval,
    this.match, {
    this.error = false,
  });
}

class AlignmentUpdate {
  final int? position;
  final Set<int> provisional;
  final List<AlignmentFact> facts;
  const AlignmentUpdate({
    this.position,
    this.provisional = const {},
    this.facts = const [],
  });
}

abstract interface class ReadingAligner {
  Future<EngineAvailability> checkAvailability(BookLanguage language);
  Future<AlignmentSession> open(AlignmentConfig config);
}

abstract interface class AlignmentSession {
  Future<AlignmentUpdate> apply(RecognitionUpdate update);
  void setVisibleRange(WordRange range);
  Future<AlignmentUpdate> finish();
  Future<void> cancel();
}

class VoiceTemplate {
  final String modelId, formatVersion;
  final DateTime registered;
  final Uint8List bytes;
  const VoiceTemplate(
    this.modelId,
    this.formatVersion,
    this.registered,
    this.bytes,
  );
}

class SpeakerInterval {
  final AudioConfig config;
  final SampleInterval interval;
  final int revision;
  final bool isFinal;
  final VoiceStatus status;
  const SpeakerInterval(
    this.config,
    this.interval,
    this.revision,
    this.isFinal,
    this.status,
  );
}

abstract interface class SpeakerVerifier {
  Future<EngineAvailability> checkAvailability(VoiceTemplate template);
  Future<SpeakerSession> open(AudioConfig config, VoiceTemplate template);
}

abstract interface class SpeakerSession {
  Stream<SpeakerInterval> get updates;
  Future<void> accept(AudioChunk chunk);
  Future<void> finish();
  Future<void> cancel();
}

class EnrollmentProgress {
  final Duration sufficientSpeech;
  final String status;
  const EnrollmentProgress(this.sufficientSpeech, this.status);
}

abstract interface class VoiceEnrollment {
  Future<EngineAvailability> checkAvailability();
  Future<EnrollmentSession> open(AudioConfig config);
}

abstract interface class EnrollmentSession {
  Stream<EnrollmentProgress> get updates;
  Future<void> accept(AudioChunk chunk);
  Future<VoiceTemplate> finish();
  Future<void> cancel();
}

abstract interface class VoiceTemplateStore {
  Future<VoiceTemplate?> load(String profile);
  Future<void> save(String profile, VoiceTemplate template);
  Future<void> delete(String profile);
}
