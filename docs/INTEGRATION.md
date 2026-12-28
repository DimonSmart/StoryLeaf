# Integrate the future Speech Lab

Replace composition-root unavailable SpeechRecognizer, ReadingAligner, VoiceEnrollment and SpeakerVerifier with local verified adapters. Implement availability and per-session ownership from lib/domain/speech.dart. Engine or language unavailable is an explicit product status, never success. Production must remain disabled until independent model validation. No model or Python runtime at Stage A.

- AudioSource yields a monotonic PCM sample interval, mono 16 kHz, small frames; no disk. Controller caps queued audio at 64 frames and excludes captured gaps from evidence.
- RecognitionUpdate revision replaces partial of one utterance; final is immutable and idempotent. Aligner may move position backward; only final facts are stored. AlignmentFact carries source identity and precise or conservative sample interval, not viewport or pixels.
- SpeakerVerifier consumes the same clock; final updates qualify only covered intervals, mismatch/uncertainty does not destroy textual coverage. Requested unavailable voice remains unavailable. Delayed verdicts refine current session facts, cancelled generation is ignored. Never derive identity probabilities.
- Wire a real enrollment screen/session through the same contracts; ordinary unavailable engine cannot register a template, demo only holds a synthetic opaque sample. SecureVoiceTemplates keeps the model and format version; validate before opening.
- Calibrate CompletionPolicy externally; ordinary manual parent confirmation currently leaves measured data untouched. Text and voice measurement are independent.
- At model integration time enable real reading controls only after ready speech/aligner; the product currently deliberately renders unavailable rather than mic with no consumer. Stage A developer audio monitor is available only through the defined build flag.

Model manifest to populate at Stage B: model ID, source URI, SHA-256, license for code AND weights, supported language, format/version, binary size, device memory/latency. Evaluate the original spec and IDD-0006, record independent datasets, no real child data in Git/CI.
