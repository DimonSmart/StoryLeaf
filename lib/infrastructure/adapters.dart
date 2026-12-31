import 'dart:typed_data';

import 'package:record/record.dart';

import '../domain/book.dart';
import '../domain/speech.dart';

const engineUnavailable = EngineAvailability(
  Availability.unavailable,
  'Speech Lab integration pending',
);

class UnavailableRecognizer implements SpeechRecognizer {
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      engineUnavailable;
  @override
  Future<SpeechSession> open(AudioConfig config, BookLanguage language) async =>
      throw StateError(engineUnavailable.reason);
}

class UnavailableAligner implements ReadingAligner {
  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async =>
      engineUnavailable;
  @override
  Future<AlignmentSession> open(AlignmentConfig config) async =>
      throw StateError(engineUnavailable.reason);
}

class UnavailableEnrollment implements VoiceEnrollment {
  @override
  Future<EngineAvailability> checkAvailability() async => engineUnavailable;
  @override
  Future<EnrollmentSession> open(AudioConfig config) async =>
      throw StateError(engineUnavailable.reason);
}

class UnavailableVerifier implements SpeakerVerifier {
  @override
  Future<EngineAvailability> checkAvailability(VoiceTemplate template) async =>
      engineUnavailable;
  @override
  Future<SpeakerSession> open(
    AudioConfig config,
    VoiceTemplate template,
  ) async => throw StateError(engineUnavailable.reason);
}

/// Never writes a recording. Recorder delivers signed PCM16 mono at requested rate.
/// Split device packets into 20ms frames, preserving leftover bytes and sample clock.
class MicrophoneSource implements AudioSource {
  final AudioRecorder _recorder = AudioRecorder();
  bool _active = false;
  bool get active => _active;
  @override
  Stream<AudioChunk> start(AudioConfig config) async* {
    if (_active) throw StateError('Microphone already active');
    if (config.sampleRate != 16000) throw ArgumentError('16 kHz required');
    if (!await _recorder.hasPermission()) {
      throw StateError('Microphone permission denied');
    }
    _active = true;
    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      var cursor = 0;
      final buffer = <int>[];
      await for (final bytes in stream) {
        if (!_active) break;
        buffer.addAll(bytes);
        while (buffer.length >= 640) {
          final frame = Uint8List.fromList(buffer.sublist(0, 640));
          buffer.removeRange(0, 640);
          final pcm = Int16List(320);
          final data = ByteData.sublistView(frame);
          for (var i = 0; i < 320; i++) {
            pcm[i] = data.getInt16(i * 2, Endian.little);
          }
          yield AudioChunk(config, cursor, pcm);
          cursor += 320;
        }
      }
      if (_active) {
        throw StateError('Microphone stream interrupted');
      }
    } finally {
      if (_active) {
        _active = false;
        await _recorder.stop();
      }
    }
  }

  @override
  Future<void> stop() async {
    if (_active) {
      _active = false;
      await _recorder.stop();
    }
  }

  Future<void> dispose() async {
    await stop();
    await _recorder.dispose();
  }
}
