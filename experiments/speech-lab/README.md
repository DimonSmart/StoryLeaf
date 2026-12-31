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
- Explain the purpose and obtain consent before recording; keep audio and personal
  metadata private outside Git/GitHub/CI, including consent and actual transcripts.
  Store the files in the local `recordings/tom-sawyer-en-001/` directory.
  The directory and everything inside it (except the top-level README) are ignored.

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
  recordings/                      # private, local files only
    README.md
    tom-sawyer-en-001/
      speaker-01-natural.m4a
      speaker-01-slow.m4a
      speaker-02-natural.wav
      speaker-02-slow.wav
      speaker-01-natural.txt       # optional actual spoken transcript
      speaker-02-natural.txt       # optional actual spoken transcript
```

Use the same anonymous ID for both takes of a speaker. `.m4a`, `.wav`, `.mp3`,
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
The next independent Speech Lab run will decode the saved source audio locally,
use the same 143-word fixture for alignment, and retain actual transcripts for
metrics. The original source audio remains untouched. Follow [IDD-0006](../../.idd/intent/IDD-0006.spike-speech-lab.md)
for the model evaluation; keep generated metrics and raw voices in private local
storage. Do not copy real recordings into Git or the CI artifacts.
- For ASR testing, compare hypotheses against the actual spoken transcript for WER,
  and separately compare alignment to this intended book text for reading coverage,
  skips, repeats and false completion. Reading errors are not ASR errors.
  Keep speakers held out across tuning and validation. Adult recordings check
  development behavior; they do not establish accuracy on children's speech.

The repository contains only the reference, instructions and input checker; no recordings, recognizer, performance claim or production speech enablement.
