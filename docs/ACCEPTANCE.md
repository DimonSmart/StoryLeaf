# Stage A acceptance evidence

This is a test ledger against the supplied specification §§13.1 and 14, not a claim about real speech.

| Acceptance bucket | Actual evidence and limits |
|---|---|
| Complete Flutter source, Android/iOS builds, dependencies | PASS at PR head 9a03575 (CI run 52306406631): Android normal debug/release/demo APK and iOS simulator normal/demo compiled. Latest changes require the new exact-head CI. APK workflow artifacts are separate. |
| Original requirements, IDD | PASS: exact supplied source preserved, official CLI plugin 2.0.120 installed, six intent owners imported; fresh interactive discovery NOT RUN. |
| Catalog and design | PASS: two complete PD works, versioned words, local licensed fonts, original cover/illustrations and attribution. Real golden renders for library, phone both orientations, tablet portrait/spread, curl, hidden controls, dark/large font, plan before/after, dashboard and synthetic enrollment. Device visual/accessibility/performance checks NOT RUN. |
| Normalization and alignment cases (§13.1) | PASS: reference RU/EN normalization, ё/е, contractions, numbers, split/merge, stable indices; synthetic partial/final, duplicate, cancellation, late and speaker verdict handling. Scripted fixtures do not establish recognition quality. Exhaustive ambiguous anchor, skipped sentence, unrelated speech, silence and backward-realignment accuracy NOT RUN; production aligner intentionally unavailable. |
| Reading mechanics | PASS: stable bookmark through viewport changes, real text layout, manually dragged curl with cancellation, reduced-motion edge navigation, no persistent chrome; goal completion leaves bookmark unchanged. No actual device animation benchmark or screen-reader session. |
| SQLite and statistics | PASS: duplicate/day/book/profile isolation, restart, voice-independent coverage, late mismatch, error and correction, persisted plan revision/mode, audio sample midnight and explicit gap, reset; actual dashboard uses persisted evidence. Exhaustive timezone travel, 7/30-day view interaction and all empty/completed dashboard golden permutations NOT RUN. |
| Daily plan policy | PASS: word/page/chapter/range calculations, bounded stable ranges, reference threshold/gap/voice policy, manual confirmation without invented facts, 120+100+80 across restart then 150 further words, replace and no automatic next-day goal; actual demo visuals of partial/completion and listening-wave active/quiet/stopped. Exhaustive UI combinations of creating/editing all goal types, historical delayed final notifications and every pending/zero/unknown golden NOT RUN. |
| Ordinary and demo boundaries | PASS: typed unavailable adapters make no facts; distinct normal/demo entry points and database/secure-store namespace; ordinary reader works and manual confirmation is independent of evidence. Demo voice and recognition are synthetic scripted fixtures. Real packaged device permissions, backup exclusion, Airplane mode and separate install/restart NOT RUN. |
| Audio and contract | PASS: deterministic synthetic PCM gap and RMS input-level silence/stop, session generation/cancellation, duplicate and late final, voice interval contract. Real dev mic source requests PCM16/16 kHz/mono, reports permission/level and does not store audio or create evidence. Native hardware format, permission revocation/interruption and sustained bounded-queue stress NOT RUN. |
| Privacy | PASS: PIN rate limits and reset tested; local secure-storage adapter, consent/revocation and synthetic enrollment exercised in widgets. Device OS keychain/backup behavior and hardware microphone NOT RUN. |
| Integration | PASS via executable store/controller and Flutter widget flows (assignment → scripted reading → restart → completion → dashboard; voice enrollment/revocation; responsive reader). Device integration test source supplied; NOT RUN on physical devices. |
| Documentation and demonstration (§14) | PASS: README commands, architecture/integration, future model manifest, original spec and intent owners, source/licence register, golden screenshots and actual Flutter pointer-frame video. No Python or models required to build. |
| Speech Lab (§13.2) | DEFERRED: actual ASR, production alignment, speaker biometrics, error calibration, pilot, real latency/RTF/FPS/RAM/battery and model selection. No fabricated performance or child recordings. |

The product flows are functional, not a scaffold. The unrun exhaustive matrix and real-device checks remain explicit release gates; simulator builds do not imply signed iPhone installation. The chosen default reader is immersive and manually navigated; speech controls appear on demand, without invented coverage.

Local: 20 executable tests (including multi-scenario widget tests), one opt-in capture test; golden tests compare the actual Flutter entry UI. Analyzer has no errors/warnings, informational SDK Material API deprecations only. Pinned Flutter 3.50.4 is compatible with the selected paper_curl graphics package.

## Windows x64 desktop verification

The verification workflow builds the unchanged normal and synthetic demo entry points as Windows Release executables, tests the native reader and SQLite through Flutter integration tests, and checks startup of each release build in a fresh CI profile. Each archive contains the full executable bundle and the pinned SQLite DLL. This does not constitute a physical Windows audio, visual-quality, speech-recognition, accessibility, or performance test.

## Experimental real English speech integration

The previous Stage A ledger is historical. See [the real application replay results](../experiments/speech-lab/results/app-replay.md). The normal application can now use explicitly installed Parakeet TDT v3 INT8 and local reference alignment; missing or unsupported models remain unavailable. Captured audio is ephemeral, and preliminary words are not saved. The separate replay workflow exercises the two adult-volunteer Speech Lab recordings and two derived controls through the same speech/session/SQLite path. The unit/UI suite covers previous partial replacement, legitimate printed repetition, insertion/retry deduplication, explicit start, preliminary wave, keyboard page navigation, and pause with final persistence.

No actual child-speech accuracy, physical Windows microphone, mobile performance or real speaker verification is claimed. Replay latency is measured in an accelerated controlled input, not a physical-device user experience benchmark.
