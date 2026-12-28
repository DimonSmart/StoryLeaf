# Current Stage A acceptance

Evidence is the executable Flutter tests and recorded renders, not a claim about real speech.

| Scope | Status / evidence |
|---|---|
| Flutter source, Android/iOS projects, pinned SDK/dependencies | PASS initial exact PR CI run 52303723469: Android debug/release/demo APK and iOS simulator normal/demo all built; changed-head CI pending |
| Exact original spec and IDD initialization/import | PASS, CLI installed, six semantic owners; fresh interactive discovery NOT RUN |
| Two full public-domain narratives, local fonts/licences | PASS, catalog parsing and UI |
| Real stable reading addresses, manual controls, portrait/tablet/phone | PASS, widget and golden renders |
| Interactive shader curl | PASS, actual mid-drag golden; physical performance NOT RUN |
| SQLite restart, duplicate evidence, goal calculations, PIN lockout | PASS, unit/integration-style tests |
| Production unavailable recognizer, separate synthetic entry and storage namespaces | PASS, source + contract tests |
| Demo 120+100+80 + 150, late/duplicate/cancellation and dashboards | PASS for tested scripted flows |
| Real microphone, iOS backup exclusion, Airplane mode on device | NOT RUN; physical device needed |
| Full Stage A scenario matrix, device accessibility and release signing | NOT RUN exhaustive physical-device matrix and signing; no public release |
| Real ASR/voice/error research, child validation, mobile benchmarks | DEFERRED TO SPEECH LAB |

No model weight, real record, or unverifiable success included. The Stage A code provides functional flows and typed adapters, but absence of real devices and exhaustive acceptance tests remains visible.

Local tests: 16 passing (plus optional capture test when requested), golden render confirmation, no analyzer errors/warnings; Flutter 3.50.4 emits informational SDK Material API deprecations. We intentionally use the pinned SDK Material library consistent with paper_curl; migrate to the extracted library when the graphics dependency follows. Device integration test exists in integration_test/reading_app_test.dart; NOT RUN on physical devices.
