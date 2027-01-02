# StoryLeaf

A little room for big stories.

StoryLeaf is an offline, tablet-first illustrated reading companion, with a quiet paper reader, a curated local library, optional daily goals, and private parent reports. The app is designed for iPad, Android tablets, iPhone and Android phones, landscape and portrait. Native Windows x64 builds also support desktop reading, development and testing.

![Library](test/goldens/library-tablet.png)

![Paper curl](test/goldens/reader-curl.png)

![Reading progress at 120/300 (synthetic demo)](test/goldens/demo-goal-before.png)

## Local reader and experimental speech recognition

The ordinary application supports **experimental local English read-aloud tracking** when the reviewed Parakeet TDT INT8 model is installed. Microphone samples and inference stay on the device; no audio recording, service account, cloud recognition, or network calls are used by the speech adapter. Russian reading and voice/identity verification remain unmeasured. The separate demo is clearly marked **synthetic**, with isolated storage; it never measures actual speech.

- Two complete books: *The Adventures of Tom Sawyer* (English) and *Филипок* (Russian).
- Local bookmarks, font and paper themes, manual GPU page curl, optional reduced movement. Nearly full-screen paper with a tiny exit; tap in the middle to reveal settings and reading controls. A miniature wave appears only while explicitly listening.
- Parent PIN, daily word/page/chapter/range goals, manual parent confirmation, date-scoped progress and analytics.
- No account, server, ads or cloud; microphone PCM stays in bounded memory and is never recorded to files.

**Collect real speech examples:** [Speech Lab experiment instructions](experiments/speech-lab/README.md) · [exact text to read aloud](experiments/speech-lab/fixtures/tom-sawyer-en-001.txt). Place recordings in `experiments/speech-lab/recordings/tom-sawyer-en-001/` (Git-tracked; commit only explicitly public-consented samples).

## Start

Pinned Flutter **3.50.4** / Dart 3.14.4. Android 10+; iOS/iPadOS 16+. Physical device verification is tracked separately in [acceptance](docs/ACCEPTANCE.md).

```bash
flutter pub get
flutter run -t lib/main.dart
flutter run -t lib/main_demo.dart
flutter analyze --no-fatal-infos
flutter test
dart format --output=none --set-exit-if-changed lib test integration_test
```

On Linux install SQLite development library; desktop debugging additionally requires standard Flutter Linux build deps and libsecret development headers. On Android:

```bash
flutter build apk --debug -t lib/main.dart
flutter build apk --debug -t lib/main_demo.dart
flutter build apk --release -t lib/main.dart
```

On macOS:

```bash
flutter build ios --simulator --debug -t lib/main.dart
flutter build ios --simulator --debug -t lib/main_demo.dart
```

On Windows 10/11 x64 install Flutter's [Windows development prerequisites](https://docs.flutter.dev/platform-integration/windows/setup) (Visual Studio with Desktop development with C++). Run from the repository root in PowerShell:

```powershell
flutter pub get
flutter run -d windows -t lib/main.dart
flutter run -d windows -t lib/main_demo.dart
flutter test integration_test/reading_app_test.dart -d windows
flutter build windows --release -t lib/main.dart
```

The Release executable is `build/windows/x64/runner/Release/storyleaf.exe`. Keep the executable, DLLs and `data/` folder together. Windows CI provides separate `storyleaf-windows-normal-x64.zip` and `storyleaf-windows-demo-x64.zip` archives; extract either into its own folder before launching. The normal and demo builds use independent local databases and secure-store namespaces. The [Microsoft Visual C++ x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist) may be required on a clean Windows installation. Windows ASR has a separate real-file replay verification; physical microphone hardware is not covered by desktop CI. Enable Windows microphone access for desktop apps for ordinary read-aloud mode and the optional developer input test.

The developer-only microphone level screen can be enabled in the ordinary build with `--dart-define=STORYLEAF_MIC_TEST=true`; it does not calculate progress or save audio.

## Install the local English speech model (once)

Windows x64: open a PowerShell terminal in the repository and explicitly run:

```powershell
.\tools\install_parakeet_windows.ps1
flutter run -d windows -t lib/main.dart
```

The installer downloads the reviewed [Parakeet TDT v3 INT8 sherpa-onnx export](https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2), checks SHA-256 (download ~465.5 MiB), and extracts ~641 MiB into `%APPDATA%/com.dimonsmart/StoryLeaf/speech-models/parakeet-v3`. It does not upload data. Packaged Windows releases use the same directory; close and reopen StoryLeaf after model installation. Alternatively extract that exact archive anywhere and set `STORYLEAF_MODEL_DIR` in the environment before launching, or use `--dart-define=STORYLEAF_MODEL_DIR=/absolute/path` for development.

The app checks the pinned model's required files before offering the microphone. Open **The Adventures of Tom Sawyer** and choose **Read aloud** on its book details page. StoryLeaf opens the saved position and starts local recognition when the page is ready. **Read** still opens the book without the microphone; tap the centre of the page and choose **Start reading aloud** to start later. The miniature wave shows actual input. Highlighted preliminary words can be revised; finalized accepted words persist and advance the continuation bookmark to the next word. Manual page turns and chapter selection still set the bookmark independently of measured reading. Pause or leave the reader to stop the microphone and flush the last utterance. Assign a goal in the parent area to see completion separately from ASR-estimated deviations. To reproduce the first Speech Lab passage in the app, choose Tom Sawyer → parent daily plan → Custom range, Start at word **179**, Last word **321** (143 words); preview the first line “The old lady pulled her spectacles down…” and start that goal. Minor errors/repetitions do not automatically prevent completion. The current model is **offline**, periodically decoding bounded audio prefixes in a background isolate; it is not native streaming and visual latency is not yet calibrated.

Linux development: extract the same archive into the application's support directory `speech-models/parakeet-v3` or set `STORYLEAF_MODEL_DIR`. Android/iOS builds include the corresponding native runtime, but the model is not bundled: for development manually copy the model to the app's support directory (Android debug `adb run-as com.dimonsmart.storyleaf` or iOS simulator app container via `xcrun simctl get_app_container`). Physical mobile installation, memory, permission handling, and battery are still validation gates; there is no automatic production model downloader.

The model is licensed CC BY 4.0 ([NVIDIA model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)); the sherpa-onnx native/Dart runtime is Apache 2.0. No child accuracy claims are made from two adult samples. See the [Speech Lab report](experiments/speech-lab/results/first-run.md).

## Demo walkthrough

Create a local synthetic nickname and PIN; open parent area, assign a goal of 300 words to Filipok or Tom Sawyer. Open the book; tap the middle of the page, then the flask menu runs scripted 120 → 100 → 80 word events, with pause or restart between runs if desired. Add 150 beyond the goal in Tom Sawyer. See real stored facts in the parent dashboard. Additional actions illustrate partial/final, duplicate delivery, repeated words, a skipped word, estimated reading error and mismatching/pending voice. Voice consent and synthetic enrollment live in parent privacy settings. The demo has no ordinary-build setting that turns on fake facts.

[Architecture](docs/ARCHITECTURE.md) · [Adapter integration](docs/INTEGRATION.md) · [Visual study](docs/READER-DESIGN.md) · [Acceptance](docs/ACCEPTANCE.md) · [IDD](.idd/intent/INDEX.md) · [Sources and licenses](assets/books/SOURCES.md).

The original requirements are preserved in [StoryLeaf-App-Spec-v2.0.md](docs/StoryLeaf-App-Spec-v2.0.md). Product truth lives in the IDD intent owners.

Android APKs are retained separately in the verification workflow artifact. iOS simulator builds do not imply iPhone provisioning or signed device installation.

[11-second UI demonstration](docs/storyleaf-demo.mp4) (actual headless Flutter curl frames and separate synthetic plan states; no audio). Reproduce the curl capture with `tools/render_demo.sh`.
