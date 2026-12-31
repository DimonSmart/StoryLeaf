import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/local_speech_replay_test.dart' show runRealSpeechReplay;

// Only the explicitly enabled model-replay workflow runs this expensive
// native test; ordinary mobile/desktop CI invokes reading_app_test.dart.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Real native Windows read-aloud replay', (tester) async {
    const model = String.fromEnvironment('STORYLEAF_MODEL_DIR');
    const fixtureRoot = String.fromEnvironment('STORYLEAF_TEST_FIXTURE_ROOT');
    expect(model, isNotEmpty);
    expect(fixtureRoot, isNotEmpty);
    // Do not pass a pub-cache library directory: the generated Windows runner
    // must use exactly the native libraries copied beside its executable.
    await runRealSpeechReplay(modelDir: model, fixtureRoot: fixtureRoot);
  }, timeout: const Timeout(Duration(minutes: 12)));
}
