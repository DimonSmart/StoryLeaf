# StoryLeaf

A little room for big stories.

StoryLeaf is an offline, tablet-first illustrated reading companion, with a quiet paper reader, a curated local library, optional daily goals, and private parent reports. The app is designed for iPad, Android tablets, iPhone and Android phones, landscape and portrait. Native Windows x64 builds also support desktop reading, development and testing.

![Library](test/goldens/library-tablet.png)

![Paper curl](test/goldens/reader-curl.png)

![Reading progress at 120/300 (synthetic demo)](test/goldens/demo-goal-before.png)

## Stage A and the Speech Lab

This is **Stage A**, a functional local reader and parent workflow. Automated speech measurement and real voice verification await independently tested Speech Lab adapters. The ordinary build never produces simulated evidence. The separately launched demo is marked **synthetic**, stores its own SQLite database and keychain namespace, and demonstrates the same evidence processing with scripted inputs. It does not measure a child's reading.

- Two complete books: *The Adventures of Tom Sawyer* (English) and *Филипок* (Russian).
- Local bookmarks, font and paper themes, manual GPU page curl, optional reduced movement. Nearly full-screen paper with a tiny exit; tap in the middle to reveal settings and reading controls. A miniature wave appears only while explicitly listening.
- Parent PIN, daily word/page/chapter/range goals, manual parent confirmation, date-scoped progress and analytics.
- No account, server, ads or cloud; no recorded voice.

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
flutter test integration_test -d windows
flutter build windows --release -t lib/main.dart
```

The Release executable is `build/windows/x64/runner/Release/storyleaf.exe`. Keep the executable, DLLs and `data/` folder together. Windows CI provides separate `storyleaf-windows-normal-x64.zip` and `storyleaf-windows-demo-x64.zip` archives; extract either into its own folder before launching. The normal and demo builds use independent local databases and secure-store namespaces. The [Microsoft Visual C++ x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist) may be required on a clean Windows installation. Real microphone hardware and ASR are not validated by these desktop builds; Windows microphone access for desktop apps must be enabled to use the developer-only input test.

The developer-only microphone level screen can be enabled in the ordinary build with `--dart-define=STORYLEAF_MIC_TEST=true`; it does not calculate progress or save audio.

## Demo walkthrough

Create a local synthetic nickname and PIN; open parent area, assign a goal of 300 words to Filipok or Tom Sawyer. Open the book; tap the middle of the page, then the flask menu runs scripted 120 → 100 → 80 word events, with pause or restart between runs if desired. Add 150 beyond the goal in Tom Sawyer. See real stored facts in the parent dashboard. Additional actions illustrate partial/final, duplicate delivery, repeated words, a skipped word, estimated reading error and mismatching/pending voice. Voice consent and synthetic enrollment live in parent privacy settings. The demo has no ordinary-build setting that turns on fake facts.

[Architecture](docs/ARCHITECTURE.md) · [Adapter integration](docs/INTEGRATION.md) · [Visual study](docs/READER-DESIGN.md) · [Acceptance](docs/ACCEPTANCE.md) · [IDD](.idd/intent/INDEX.md) · [Sources and licenses](assets/books/SOURCES.md).

The original requirements are preserved in [StoryLeaf-App-Spec-v2.0.md](docs/StoryLeaf-App-Spec-v2.0.md). Product truth lives in the IDD intent owners.

Android APKs are retained separately in the verification workflow artifact. iOS simulator builds do not imply iPhone provisioning or signed device installation.

[11-second UI demonstration](docs/storyleaf-demo.mp4) (actual headless Flutter curl frames and separate synthetic plan states; no audio). Reproduce the curl capture with `tools/render_demo.sh`.
