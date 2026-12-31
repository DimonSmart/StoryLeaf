import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../domain/book.dart';
import '../domain/speech.dart';

/// Experimental English reading inference. No downloading, audio files, or
/// network access here. The exact model is installed separately by the adult.
class ParakeetRecognizer implements SpeechRecognizer {
  static const modelName = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8';
  static const requiredFiles = {
    'encoder.int8.onnx': 42455691,
    'encoder.int8.weights': 610897920,
    'decoder.int8.onnx': 11845274,
    'joiner.int8.onnx': 6355277,
    'tokens.txt': 93939,
  };
  final String modelDirectory;
  final String? nativeLibraryDirectory;
  const ParakeetRecognizer(this.modelDirectory, {this.nativeLibraryDirectory});

  @override
  Future<EngineAvailability> checkAvailability(BookLanguage language) async {
    // English was tested on adult speech. Other languages remain explicitly
    // unavailable, despite the model card listing additional languages.
    if (language != BookLanguage.en) {
      return const EngineAvailability(
        Availability.unsupportedLanguage,
        'English only in this experimental build',
      );
    }
    for (final entry in requiredFiles.entries) {
      final file = File(path.join(modelDirectory, entry.key));
      if (!await file.exists() || await file.length() != entry.value) {
        return const EngineAvailability(
          Availability.unavailable,
          'Local Parakeet model not installed',
        );
      }
    }
    return const EngineAvailability(Availability.ready);
  }

  @override
  Future<SpeechSession> open(AudioConfig config, BookLanguage language) async {
    if (!(await checkAvailability(language)).ready ||
        config.sampleRate != 16000) {
      throw StateError('Local recognition unavailable');
    }
    final worker = await _ParakeetWorker.open(
      modelDirectory,
      nativeLibraryDirectory,
    );
    return _OfflineReadingSession(config, worker);
  }
}

/// Bounded, pause-aware offline recognition. Partial results replace the
/// previous prefix of the same utterance; final results are immutable. Native
/// inference runs in one dedicated isolate, never on the UI or capture queue.
class _OfflineReadingSession implements SpeechSession {
  final AudioConfig config;
  final _ParakeetWorker worker;
  final _updates = StreamController<RecognitionUpdate>.broadcast();
  final _pcm = <Int16List>[];
  int _samples = 0, _quiet = 0, _voiced = 0, _start = 0;
  int _utterance = 0, _revision = 0, _partialAt = 0, _scheduled = 0;
  int? _expected;
  bool _ending = false, _cancelled = false, _failed = false;
  Future<void> _tail = Future.value();
  Future<void>? _closing;

  _OfflineReadingSession(this.config, this.worker);
  @override
  Stream<RecognitionUpdate> get updates => _updates.stream;

  @override
  Future<void> accept(AudioChunk chunk) async {
    if (_ending ||
        _failed ||
        _cancelled ||
        chunk.config.sessionId != config.sessionId ||
        chunk.config.generation != config.generation)
      return;
    if (chunk.gap || (_expected != null && chunk.startSample != _expected)) {
      _seal();
      _expected = chunk.endSample;
      if (chunk.gap) return;
    }
    _expected = chunk.endSample;
    if (chunk.pcm.isEmpty) return;
    if (_samples == 0) _start = chunk.startSample;
    _pcm.add(Int16List.fromList(chunk.pcm));
    _samples += chunk.pcm.length;
    // Small speech gate only; not a calibrated VAD. Keep quiet samples in a
    // segment to preserve absolute timestamps. Bound a segment to 30 seconds.
    var squares = 0.0;
    for (final value in chunk.pcm) {
      squares += value.toDouble() * value;
    }
    if (sqrt(squares / chunk.pcm.length) < 260) {
      _quiet += chunk.pcm.length;
    } else {
      _quiet = 0;
      _voiced += chunk.pcm.length;
    }
    if (_samples >= 30 * config.sampleRate ||
        (_samples >= 12 * config.sampleRate && _quiet >= config.sampleRate)) {
      _seal();
    } else if (_scheduled == 0 &&
        _voiced >= config.sampleRate ~/ 3 &&
        _samples >= 3 * config.sampleRate &&
        (_partialAt == 0 || _samples - _partialAt >= 4 * config.sampleRate)) {
      _partialAt = _samples;
      _submit(_snapshot(), _start, _utterance, false);
    }
  }

  Int16List _snapshot() {
    final out = Int16List(_samples);
    var offset = 0;
    for (final frame in _pcm) {
      out.setRange(offset, offset + frame.length, frame);
      offset += frame.length;
    }
    return out;
  }

  void _seal() {
    if (_samples == 0) return;
    if (_voiced >= config.sampleRate ~/ 4) {
      // A slow device must not accumulate unbounded microphone audio. Abort
      // honestly rather than pretending dropped samples were recognized.
      if (_scheduled >= 3) {
        _failed = true;
        if (!_updates.isClosed)
          _updates.addError(StateError('Local recognizer cannot keep up'));
      } else {
        _submit(_snapshot(), _start, _utterance, true);
      }
    }
    _utterance++;
    _pcm.clear();
    _samples = _quiet = _voiced = _partialAt = 0;
  }

  void _submit(Int16List pcm, int start, int utterance, bool finalResult) {
    _scheduled++;
    _tail = _tail.then((_) async {
      try {
        if (_cancelled || _failed) return;
        final result = await worker.decode(pcm, config.sampleRate);
        if (_cancelled || _failed || _updates.isClosed) return;
        final end = start + pcm.length;
        _updates.add(
          RecognitionUpdate(
            config,
            '$utterance',
            ++_revision,
            finalResult,
            SampleInterval(start, end),
            _wordTokens(
              result.$1,
              result.$2,
              result.$3,
              start,
              end,
              config.sampleRate,
            ),
          ),
        );
      } catch (_) {
        _failed = true;
        if (!_cancelled && !_updates.isClosed) {
          _updates.addError(StateError('Local recognition interrupted'));
        }
      } finally {
        _scheduled--;
      }
    });
  }

  @override
  Future<void> finish() {
    if (_closing != null) return _closing!;
    _ending = true;
    if (!_failed) _seal();
    return _closing = _close();
  }

  @override
  Future<void> cancel() {
    _cancelled = true;
    _ending = true;
    _pcm.clear();
    return _closing ??= _close();
  }

  Future<void> _close() async {
    await _tail;
    await worker.close();
    await _updates.close();
  }
}

final _wordPattern = RegExp(
  r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*",
  unicode: true,
);

/// Convert SentencePiece starts to lexical word intervals. If the decoder's
/// displayed text and token pieces disagree, preserve its actual text with the
/// conservative whole-utterance interval, rather than invent timing.
List<RecognizedToken> _wordTokens(
  String text,
  List<String> pieces,
  List<double> timestamps,
  int start,
  int end,
  int rate,
) {
  final shown = _wordPattern.allMatches(text).map((m) => m.group(0)!).toList();
  List<RecognizedToken> fallback() => [
    for (final word in shown)
      RecognizedToken(word, interval: SampleInterval(start, end)),
  ];
  if (pieces.isEmpty ||
      pieces.length != timestamps.length ||
      timestamps.any((v) => !v.isFinite))
    return fallback();
  final buffer = StringBuffer();
  final indices = <int>[];
  for (final (index, piece) in pieces.indexed) {
    final s = piece.replaceAll('▁', ' ');
    buffer.write(s);
    indices.addAll(List.filled(s.length, index));
  }
  final matches = _wordPattern.allMatches(buffer.toString()).toList();
  if (matches.length != shown.length) return fallback();
  for (var i = 0; i < shown.length; i++) {
    if (normalizeWord(shown[i], BookLanguage.en) !=
        normalizeWord(matches[i].group(0)!, BookLanguage.en))
      return fallback();
  }
  int sample(int index) =>
      (start + (timestamps[index] * rate).round()).clamp(start, end);
  return [
    for (final (index, match) in matches.indexed)
      () {
        final tokenStart = min(sample(indices[match.start]), end - 1);
        final next = indices[match.end - 1] + 1;
        final tokenEnd = next < pieces.length
            ? max(tokenStart + 1, sample(next))
            : end;
        return RecognizedToken(
          shown[index],
          interval: SampleInterval(tokenStart, tokenEnd),
        );
      }(),
  ];
}

class _ParakeetWorker {
  final Isolate isolate;
  final SendPort commands;
  final ReceivePort errors;
  final Future<dynamic> terminated;
  _ParakeetWorker(this.isolate, this.commands, this.errors, this.terminated);

  static Future<_ParakeetWorker> open(
    String model,
    String? nativeLibraryDirectory,
  ) async {
    final ready = ReceivePort();
    final errors = ReceivePort();
    final isolate = await Isolate.spawn(
      _recognizerIsolate,
      (ready.sendPort, model, nativeLibraryDirectory),
      onError: errors.sendPort,
      onExit: errors.sendPort,
    );
    try {
      final terminated = errors.first;
      final reply = await Future.any([ready.first, terminated])
          .timeout(const Duration(seconds: 45));
      if (reply is! SendPort)
        throw StateError('Could not initialize native speech engine');
      // A separate error port is retained only to avoid unhandled isolate errors.
      return _ParakeetWorker(isolate, reply, errors, terminated);
    } catch (_) {
      isolate.kill(priority: Isolate.immediate);
      errors.close();
      rethrow;
    } finally {
      ready.close();
    }
  }

  Future<(String, List<String>, List<double>)> decode(
    Int16List pcm,
    int rate,
  ) async {
    final reply = ReceivePort();
    try {
      commands.send((
        reply.sendPort,
        TransferableTypedData.fromList([pcm.buffer.asUint8List()]),
        rate,
      ));
      final result = await Future.any([reply.first, terminated])
          .timeout(const Duration(seconds: 90));
      if (result is! List || result.length != 3)
        throw StateError('Local decoding failed');
      return (
        result[0] as String,
        (result[1] as List).cast<String>(),
        (result[2] as List).cast<double>(),
      );
    } finally {
      reply.close();
    }
  }

  Future<void> close() async {
    final reply = ReceivePort();
    try {
      commands.send(reply.sendPort);
      await Future.any([reply.first, terminated])
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      isolate.kill(priority: Isolate.immediate);
    } finally {
      reply.close();
      errors.close();
    }
  }
}

void _recognizerIsolate((SendPort, String, String?) args) {
  final (ready, dir, library) = args;
  sherpa.OfflineRecognizer? recognizer;
  try {
    if (Platform.isWindows) {
      // System32 can contain an older ONNX Runtime with the same DLL name.
      // Load our pinned runtime from the app's bundle first, using its absolute
      // path; this also makes the dependency available to the Sherpa C API.
      final nativeDir = path.absolute(
        library ?? path.dirname(Platform.resolvedExecutable),
      );
      DynamicLibrary.open(path.join(nativeDir, 'onnxruntime.dll'));
      sherpa.initBindings(nativeDir);
    } else {
      sherpa.initBindings(library);
    }
    recognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: path.join(dir, 'encoder.int8.onnx'),
            decoder: path.join(dir, 'decoder.int8.onnx'),
            joiner: path.join(dir, 'joiner.int8.onnx'),
          ),
          tokens: path.join(dir, 'tokens.txt'),
          modelType: 'nemo_transducer',
          numThreads: 4,
          provider: 'cpu',
          debug: false,
        ),
      ),
    );
  } catch (_) {
    recognizer?.free();
    ready.send(null);
    return;
  }
  final engine = recognizer;
  final commands = ReceivePort();
  ready.send(commands.sendPort);
  commands.listen((message) {
    if (message is SendPort) {
      engine.free();
      commands.close();
      message.send(true);
      return;
    }
    final (reply, data, rate) =
        message as (SendPort, TransferableTypedData, int);
    sherpa.OfflineStream? stream;
    try {
      final pcm = data.materialize().asInt16List();
      final samples = Float32List(pcm.length);
      for (var i = 0; i < pcm.length; i++) {
        samples[i] = pcm[i] / 32768.0;
      }
      stream = engine.createStream();
      stream.acceptWaveform(samples: samples, sampleRate: rate);
      engine.decode(stream);
      final result = engine.getResult(stream);
      reply.send([result.text, result.tokens, result.timestamps]);
    } catch (_) {
      reply.send(null);
    } finally {
      stream?.free();
    }
  });
}
