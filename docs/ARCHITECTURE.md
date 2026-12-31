# Architecture guide

```
main.dart --> bootstrap --> StoryModel --> Reader/Parent/Library
                         |            --> ReadingStore (SQLite)
                         |            --> ParentPin / VoiceTemplateStore
                         +--> ReadingSessionController
                              AudioSource -> SpeechSession -> AlignmentSession
                              SpeakerSession -> interval verdict
                              -> final WordEvidence -> SQLite -> Coverage -> Goal
main_demo.dart --> same bootstrap with Scripted... adapters, isolated namespace
```

The domain is pure Dart. Layout uses actual text metrics and a stable word-index edition model; graphics never change confirmed reading. A BookEdition is immutable and identified by the versioned catalog ID. Page numbers are derived, bookmarks independent from evidence. IDs span one book, not one display. The store holds only final facts, not audio or ASR tokens. SQLite preserves file DB and transactional inserts/date-specific facts, plan revisions and settings. PIN uses salted PBKDF2 and persistent lockout. Voice template is opaque and stored in OS secure storage. Android backup is disabled; iOS attempts folder exclusion through a native channel (device verification required).

The agent-facing IDD source is in .idd/intent. The original owner spec is retained unmodified as evidence.

The ordinary English speech adapter is experimental: `ParakeetRecognizer` owns one local native ONNX worker isolate during an explicit microphone-reading session. The capture callback only appends bounded PCM samples and schedules work; it does not invoke ONNX or write audio. Prefix hypotheses replace provisional text positions, final segments feed `LocalReadingAligner` and the existing session controller. Reference-aware repeated-phrase alignment distinguishes completion from ASR-estimated deviations; SQLite receives only final word facts, never raw audio or transcripts. The demo remains isolated.
