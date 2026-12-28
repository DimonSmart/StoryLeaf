import 'infrastructure/adapters.dart';
import 'infrastructure/bootstrap.dart';

Future<void> main() => bootstrap(
  recognizer: UnavailableRecognizer(),
  aligner: UnavailableAligner(),
  enrollment: UnavailableEnrollment(),
  verifier: UnavailableVerifier(),
);
