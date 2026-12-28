import 'infrastructure/bootstrap.dart';
import 'domain/reading.dart';
import 'demo/demo_adapters.dart';
import 'demo/demo_driver.dart';

Future<void> main() => bootstrap(
  recognizer: ScriptedRecognizer(),
  aligner: ScriptedAligner(),
  enrollment: ScriptedEnrollment(),
  verifier: ScriptedVerifier(),
  policy: const ReferenceCompletionPolicy(),
  demoAction: runDemo,
  demo: true,
);
