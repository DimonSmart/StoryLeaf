# Speech Lab — recording fixture

The fixed English reading target for the first independent ASR/alignment experiment is
[**The Adventures of Tom Sawyer, Chapter I — tom-sawyer-en-001**](fixtures/tom-sawyer-en-001.txt).
The 143-word passage is extracted verbatim from the app's public-domain edition
(Mark Twain, 1876; Project Gutenberg #74). The [manifest](fixtures/tom-sawyer-en-001.json)
pins the asset, chapter and paragraph range, exact UTF-8 bytes and SHA-256.
Do not paraphrase, silently correct or change the reference text between speakers.

## Recordings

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
  Local scratch recordings can be stored in the ignored `recordings/` directory.
- For ASR testing, compare hypotheses against the actual spoken transcript for WER,
  and separately compare alignment to this intended book text for reading coverage,
  skips, repeats and false completion. Reading errors are not ASR errors.
  Keep speakers held out across tuning and validation. Adult recordings check
  development behavior; they do not establish accuracy on children's speech.

Reference text only; no recording, recognizer, performance claim or production
speech enablement is introduced by this fixture.
