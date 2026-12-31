# Speech Lab — first reading experiment

The fixed English reading target for the first independent ASR/alignment experiment is
[**The Adventures of Tom Sawyer, Chapter I — tom-sawyer-en-001**](fixtures/tom-sawyer-en-001.txt).
The 143-word passage is extracted verbatim from the app's public-domain edition
(Mark Twain, 1876; Project Gutenberg #74). The [manifest](fixtures/tom-sawyer-en-001.json)
pins the asset, chapter and paragraph range, exact UTF-8 bytes and SHA-256.
Do not paraphrase, silently correct or change the reference text between speakers.

## 1. Prepare recordings

Send each reader the [exact 143-word text](fixtures/tom-sawyer-en-001.txt).
Start a phone voice recorder (iPhone Voice Memos, Android Recorder, or another
local recorder), read the passage and stop. No extra spoken introduction is
needed. Record at a comfortable distance and avoid music or background voices
for this first baseline. No special microphone or app is required.

## 2. File naming and folder structure

- Ask each consenting adult volunteer to read the entire fixture naturally, starting
  at the beginning and stopping at the end. Use the same text for every speaker.
- If possible, record two takes: natural pace and slower reading. Include natural
  pauses; if a participant misreads a word or repeats a phrase, retain that take
  rather than silently editing it. A separate transcript of what was actually
  spoken can be annotated after recording.
- Use one audio file per take, with anonymous IDs such as `speaker-01-natural.m4a` and
  `speaker-01-slow.m4a`. Preserve original audio; record language/accent, noisy/quiet
  environment and approximate microphone distance only if the volunteer agrees.
- Explain the purpose and obtain consent before recording. Store the files in
  `recordings/tom-sawyer-en-001/`. This folder is tracked normally by Git.
  Commit only samples whose speakers explicitly agreed to public distribution;
  keep non-public audio, consent records, personal metadata and non-public
  transcripts outside the checkout. The repository is public.

From the repository root, create the folder once:

```powershell
mkdir experiments\speech-lab\recordings\tom-sawyer-en-001
```

On Linux/macOS: `mkdir -p experiments/speech-lab/recordings/tom-sawyer-en-001`.
The resulting layout should be:

```text
experiments/speech-lab/
  README.md
  fixtures/
    tom-sawyer-en-001.txt           # identical reference for everyone
    tom-sawyer-en-001.json          # hash and source metadata
  recordings/                      # approved public samples
    README.md
    tom-sawyer-en-001/
      speaker-01-natural.m4a
      speaker-01-slow.m4a
      speaker-02-natural.wav
      speaker-02-slow.wav
      speaker-01-natural.txt       # optional actual spoken transcript
      speaker-02-natural.txt       # optional actual spoken transcript
```

Use the same anonymous ID for both takes of a speaker. For multiple recordings in the same pace, use `reader-a-01-natural.mp3` and `reader-a-02-natural.mp3`; the prefix before the take number identifies the same speaker. The two existing Mike recordings follow this pattern and represent ONE speaker. `.m4a`, `.wav`, `.mp3`,
`.flac`, `.ogg`, and `.webm` are accepted input filename extensions for the
collection stage; do not convert the original just to match an extension.
The transcription sidecar has the same stem as the audio and records words
actually spoken, including skips/repetitions/misread words (not the reference).

## 3. Check the prepared corpus

From the repository root:

```bash
python experiments/speech-lab/check_inputs.py
```

This checks the exact fixture against the book asset, reports files/takes and
missing transcript sidecars. It does not run ASR or read voice contents.

## 4. Run the research after collection

The current Stage A app does **not** contain a real Parakeet/Whisper analyzer.
The independent Speech Lab runner decodes the saved source audio locally,
use the same 143-word fixture for alignment, and retain actual transcripts for
metrics. The original source audio remains untouched. Follow [IDD-0006](../../.idd/intent/IDD-0006.spike-speech-lab.md)
for the model evaluation. Keep non-public voice data and raw participant metadata
outside the repository and CI artifacts.
- For ASR testing, compare hypotheses against the actual spoken transcript for WER,
  and separately compare alignment to this intended book text for reading coverage,
  skips, repeats and false completion. Reading errors are not ASR errors.
  Keep speakers held out across tuning and validation. Adult recordings check
  development behavior; they do not establish accuracy on children's speech.

The experiment is independent of the app and does not enable production speech
measurement. On a local computer with Python 3.12 and FFmpeg:

```bash
python -m venv .speech-venv
# Activate the venv (Windows: .speech-venv\Scripts\activate.bat)
python -m pip install -r experiments/speech-lab/requirements.txt
```

Download/extract the [sherpa-onnx Parakeet TDT 0.6B v3 INT8 archive](https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2)
in a directory outside the repository. Keep the weights and `ort.config` next
to the encoder. NVIDIA's [model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
lists CC BY 4.0; the sherpa-onnx runtime is Apache 2.0. Use the same exact
package and weights hashes recorded by the runner for reproducibility.

```bash
python experiments/speech-lab/run_experiment.py --backend parakeet --model-dir PATH_TO_EXTRACTED_MODEL --threads 4 --negative-controls --output PATH_OUTSIDE_REPO/parakeet.json
```

For the independent Whisper control, download the
[Systran faster-whisper-small.en model](https://huggingface.co/Systran/faster-whisper-small.en)
to a local directory (model weights only; MIT license), then run:

```bash
python experiments/speech-lab/run_experiment.py --backend whisper --model-dir PATH_TO_WHISPER_MODEL --threads 4 --output PATH_OUTSIDE_REPO/whisper.json
```

The optional `--negative-controls` cuts the first real recording in memory (an incomplete prefix and a long middle omission); it never modifies the originals.

The runner passes audio only to local inference. Output contains model hypotheses,
book alignment, timing, retrospective progress, and a **provisional** completion
decision. Book edit rate is not ASR WER. With an independently reviewed actual
spoken transcript sidecar (not the book reference or unreviewed ASR hypothesis),
a separate recognition comparison is possible.

Completion is independent of quality: minor omissions, substitutions and
repeated phrases affect quality, not whether a sufficiently covered excerpt
was completed. The experimental policy requires 90% matched positions,
start/end anchors, and no unmatched run longer than eight words. It credits the
full assignment only if complete; otherwise credits matched positions. These
are hypotheses for more experiments, not calibrated production thresholds.

```bash
cd experiments/speech-lab
python -m unittest -v test_experiment.py
```

First recorded result: [experiment report](results/first-run.md) and [machine-readable results](results/first-run.json).
