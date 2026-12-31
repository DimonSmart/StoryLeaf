# Experimental application replay — 31 December 2026

The ordinary app now runs the same local reviewed Parakeet TDT 0.6B v3 INT8 sherpa-onnx export as [the earlier full-file experiment](first-run.md). This run exercises the actual Dart `ParakeetRecognizer`, background native worker, `LocalReadingAligner`, `ReadingSessionController`, SQLite evidence repository and `LocalTextCompletionPolicy`, rather than the earlier Python full-file batch process. All audio stays local. Neither model-derived hypotheses nor estimated error positions are independent human transcripts.

## Result

The two natural adult readings both completed the 143-word assignment. Both physically incomplete controls remained incomplete, including the middle-cut recording that reaches the final sentence. Preliminary progress appeared in all four cases, and only final accepted positions were persisted. Repetitions and minor mismatches affected estimated quality but never added unique read words.

| Case | Audio (s) | Unique matched / 143 | Estimated affected word positions | Largest missing run | Goal | Partial changes | First partial (ms) | Max interval between distinct partials (ms) | Final stop/flush (ms) |
|---|---:|---:|---:|---:|---|---:|---:|---:|---:|
| Mike-01 natural | 101.54 | 138 (96.5%) | 13 | 1 | Complete | 22 | 2009 | 5102 | 2234 |
| Mike-02 natural | 99.96 | 132 (92.3%) | 13 | 6 | Complete | 19 | 4563 | 2845 | 846 |
| First 75% of take 1 | 76.16 | 110 (76.9%) | 6 | 31 | Incomplete | 17 | 2133 | 3024 | 2098 |
| Middle 20% removed | 81.24 | 98 (68.5%) | 12 | 38 | Incomplete | 15 | 2111 | 4906 | 537 |

The full local controller test passed all assertions. The run lasted 3:40 overall; the cases took 63.38, 59.81, 47.65 and 47.82 seconds including model initialization and finalization. This is intentionally a **2x-paced** PCM replay (20 ms frames, nominal 10 ms wall-time gaps), not a realistic physical-device microphone latency or RTF benchmark. First-partial timing starts after the session/model opens; the maximum interval measures changes to the provisional word set (not every decoder invocation). The initial 3s/periodic 4s audio-prefix policy is **offline**, not a streaming ASR model. Mobile memory, battery, speech delay and FPS remain unmeasured. The second sample's first useful partial was slower than the first sample; this is a reason to measure on actual hardware before treating the latency target as achieved.

## Reproduction

Use the reviewed model archive and SHA-256 from [first-run.md](first-run.md). Windows installation script: `tools/install_parakeet_windows.ps1`. The executable test needs FFmpeg only for decoding the consented recorded fixtures, not to run StoryLeaf itself.

```bash
export STORYLEAF_REAL_ASR=1
export STORYLEAF_MODEL_DIR=/absolute/path/to/extracted/parakeet/model
export STORYLEAF_SHERPA_LIB_DIR=/absolute/path/to/sherpa_onnx_linux-1.13.4/linux/x64
export LD_LIBRARY_PATH="$STORYLEAF_SHERPA_LIB_DIR:$LD_LIBRARY_PATH"
flutter test test/local_speech_replay_test.dart
```

Linux x86-64, CPU/four inference threads, exact 1.13.4 native package, 16kHz mono signed PCM. Windows uses the corresponding pinned native DLL via the separate path-scoped CI workflow and actual native runner; unlike `flutter_tester.exe`, it loads the bundled ONNX DLL beside the application (rather than the older DLL present in System32). Hardware microphone, additional languages and identity/voice verification are not validated by these replays.

The UI regression independently exercises the actual read-aloud control with a controlled audio/recognition boundary: no automatic capture, show the waveform and preliminary progress without persisting it, keyboard page navigation while listening, stop via the compact wave and persist accepted words, plus explicit cancel during engine preparation. The actual-model replay above is the recognition and persisted-goal verification; the UI test is not a recognition-quality benchmark.
