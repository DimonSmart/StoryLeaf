import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'domain/local_alignment.dart';
import 'infrastructure/adapters.dart';
import 'infrastructure/bootstrap.dart';
import 'infrastructure/parakeet_recognizer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const configured = String.fromEnvironment('STORYLEAF_MODEL_DIR');
  final override = configured.isNotEmpty
      ? configured
      : Platform.environment['STORYLEAF_MODEL_DIR'];
  final modelDirectory = override != null && override.isNotEmpty
      ? override
      : path.join(
          (await getApplicationSupportDirectory()).path,
          'speech-models',
          'parakeet-v3',
        );
  await bootstrap(
    recognizer: ParakeetRecognizer(modelDirectory),
    aligner: const LocalReadingAligner(),
    policy: const LocalTextCompletionPolicy(),
    enrollment: UnavailableEnrollment(),
    verifier: UnavailableVerifier(),
  );
}
