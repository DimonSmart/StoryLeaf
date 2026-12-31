# First local Speech Lab experiment — 31 December 2026

## Decision

Both genuine readings of the 143-word passage count as **completed**. Minor deviations belong to the separate quality assessment. Both receive 143 assignment words, not 161/148 recognized words and not only 136/133 exact matches. Repetitions never add credit. The physically incomplete prefix and the reading with a large middle cut both fail completion even when the latter reaches the final sentence.

## Inputs and run conditions

- One adult volunteer, two natural readings; 48 kHz stereo MP3 originals, converted in memory to 16 kHz mono PCM. Neither recording was changed or sent to an inference API.
- Source commit `18e5ebf342373ba30a689826bc17972458aac81e`; exact 143-word fixture SHA-256 `dd65575f8f86e9293f76207fa8980947fe6c8d93659579e9898d205526668d86`. Audio and actual model-file checksums are pinned in [first-run.json](first-run.json).
- NVIDIA Parakeet TDT 0.6B v3 (INT8 sherpa-onnx export, sherpa-onnx 1.13.4, CPU, four inference threads, greedy search; CC BY 4.0 model / Apache 2.0 runtime). [Model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) · [export documentation](https://k2-fsa.github.io/sherpa/onnx/pretrained_models/offline-transducer/nemo-transducer-models.html).
- Independent control: Whisper small.en (Systran CTranslate2 conversion, faster-whisper 1.2.1, CPU INT8, four threads, beam 5, no VAD, no previous-segment conditioning; MIT). [Model card](https://huggingface.co/Systran/faster-whisper-small.en).
- Cloud Linux x86-64, AMD EPYC 9V74, shared workload. Measure inference wall-clock excluding model initialization and FFmpeg decode; RTF = inference seconds / PCM seconds. These are desktop CPU measurements, not mobile performance claims.

## Results: quality versus completion

| Model | Take | Audio s | Inference s | RTF | Matched book positions | Sub / Del / Ins | Book edit rate | Alignment F1 | Completed | Assignment credit |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|
| parakeet | Mike-01-natural.mp3 | 101.54 | 11.19 | 0.110 | 136/143 (95.1%) | 7 / 0 / 17 | 16.8% | 89.8% | YES | 143 |
| parakeet | Mike-02-natural.mp3 | 99.96 | 11.53 | 0.115 | 133/143 (93.0%) | 3 / 7 / 11 | 14.7% | 91.8% | YES | 143 |
| whisper | Mike-01-natural.mp3 | 101.54 | 12.39 | 0.122 | 135/143 (94.4%) | 8 / 0 / 17 | 17.5% | 89.2% | YES | 143 |
| whisper | Mike-02-natural.mp3 | 99.96 | 12.57 | 0.126 | 130/143 (90.9%) | 6 / 7 / 9 | 15.4% | 90.3% | YES | 143 |

Initialization: Parakeet 2.83 s; Whisper 2.29 s. Parakeet previous repeats varied from ~8 to 11.5 s per file on the same host; the final run is reported above. Both are faster than audio wall time. This is not a calibrated speed comparison or a streaming-latency measurement.

**Important:** these are book-to-ASR-hypothesis metrics, not recognizer WER or verified reading-error rates. No independent verbatim ground truth exists for these recordings. The speaker really made some errors, but an ASR substitution or omission can also be the recognizer. The quality indicators describe the observed hypothesis; no final grade is claimed. F1 uses exact recognized-token precision and exact unique-book-position recall, accepting declared book spoken forms such as stove-lids → stove lids.

## Evidence of repetitions and uncertain words

- In both hypotheses for take 1, the phrase around 11–16 s includes a retry of “she then she” and “put them”. Parakeet flags 5 inserted words as candidate repetitions, plus the partial restart “spec spectacles”, which Whisper smooths away.
- For take 2, both models show “of you of you” (~68–69 s) and “this time ... this time” (~74–75 s). Parakeet flags 4 inserted candidate repeat words. These are hypotheses, not a counted human error inventory.
- At ~90–94 s of take 2, both models struggle around the sentence ending in “the cat”; both retain the final sentence. Parakeet treats book positions 130–134 as unmatched, while Whisper proposes different words. This is a key manual-review interval, not grounds to fail passage completion.
- At ~99–101 s of take 1, Parakeet proposes “a bead” and Whisper “a beat”. Listen before assigning a pronunciation/word error. Agreement between models is useful review evidence, not proof.

## Retrospective progress from Parakeet timestamps

| Audio time | Take 1 matched / frontier | Take 2 matched / frontier |
|---:|---:|---:|
| 10s | 13 / 13 | 11 / 11 |
| 30s | 36 / 36 | 39 / 40 |
| 60s | 79 / 81 | 78 / 81 |
| 90s | 126 / 129 | 124 / 128 |
| End | 136 / 143 | 133 / 143 |

The matched count measures evidence of unique correct book positions; the frontier is the highest reached matching position. After confirmed completion, the assignment receives the full passage credit. Parakeet timestamps are approximate last wordpiece starts; this uses the final full-file alignment and **is not a streaming implementation**.

## Negative controls

| Derived audio (first recording) | Matched / 143 | End anchor | Longest missed run | Completed |
|---|---:|---|---:|---|
| retain first 75% of source (76.16s) | 110 | False | 31 | False |
| remove central 20% of source (81.24s) | 110 | True | 19 | False |

The physical middle cut still reaches the final words but does not count as completion. Deterministic text controls additionally reject a 130-word prefix, a 10-word middle omission with otherwise complete text, unrelated repeated tokens, a suffix-only read and a jump to the end. Controlled minor errors still complete. Regression tests recompute both models’ decisions from actual saved hypotheses and both physically edited controls.

## Next: independently annotate and validate streaming

1. Listen to the unmodified original at ordinary and slower playback. Transcribe the actual speech, including full-word repeats, incomplete words, replacements and omissions; do not silently restore the book. Mark unclear syllables separately and retain timestamps. Start with the ~11–16, ~68–75 and ~90–101 s intervals above.
2. A second reviewer checks uncertain words against audio, without using the book to fill gaps. Save one same-stem .txt sidecar only after review (private unless specifically consented for publication). The runner can then compare the recognition hypothesis with that independently reviewed transcript and separately align the spoken text against the book. Report actual ASR WER separately.
3. Add more speakers, preferably children with consent, languages and different devices; hold out speakers across calibration. Measure partial/confirmed output, actual display delay, false completion and mobile memory/battery. Parakeet v3 is a good candidate on this CPU evidence, but no production adapter or child accuracy claim is justified from one adult.

The exact hypotheses, per-deviation operations, checkpoints, package/model hashes and measured timings are available in [first-run.json](first-run.json).
