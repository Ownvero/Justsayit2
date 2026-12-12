# Meeting recording and file transcription

Recording requires a fresh confirmation for each meeting. Microphone capture uses AVFoundation. Enabling Mac audio uses a ScreenCaptureKit stream with separate microphone and system channels. The capture delegate subscribes only to audio. System audio may include notifications and the microphone can pick up echoes. Headphones are preferable. Channel names identify sources, not individuals. Correct speaker names and transcript text per excerpt.

## Recovery and privacy

- One capture lock excludes concurrent dictation. A serial queue closes PCM files about every twelve seconds and preserves offsets from sample timestamps. Recognition runs one section at a time with the locally installed Apple speech language. Audio waits on disk when recognition falls behind. Recording stops on reported session failure, sleep, low disk space or an explicit stop.
- Import accepts up to 50 local files per batch, decoding each first audio track to 16 kHz mono in bounded buffers. Each section spans up to about two minutes. No video is retained. Cancelling while the import is still decoding discards the incomplete local copy. Cancelling transcription preserves the pending sections for Resume. Reimport the original to finish a partially decoded file after a crash.
- The meeting catalogue uses one versioned record per meeting in the shared SQLite library. The app commits processed file names and timed lines together before removing temporary audio. On reopening it discovers unprocessed sections and cleans up previously committed temporary files. The last recording section can be incomplete following a crash.
- Retention is off by default. Playback requires choosing to keep audio. Delete removes the local meeting, including any pending files. The original import stays untouched. Meeting data is separate from dictation history and its backup policy. Unfinished audio remains locally until processed or explicitly deleted. Disk encryption is a separate system setting.
- Summary excerpts are drawn directly from the transcript. Possible commitments and decisions use English phrase matching and require review. The search field filters locally. Export includes the complete transcript in TXT, Markdown, PDF, CSV, JSON, SRT or WebVTT. Shared exports may contain sensitive content.

## Verification

The meeting tests first failed on absent checkpoint, editing, writer, library and batch interfaces. Each capability was exercised after implementation. Run from the repository root with a Swift 6.2 toolchain and a macOS 26 SDK.

```sh
mkdir -p .build
Scripts/swiftc -parse-as-library -lsqlite3 Sources/Library/LocalStore.swift \
  Sources/Library/CaptureLock.swift Sources/Voice/Recognition.swift \
  Sources/Voice/VoiceSettings.swift Sources/Meetings/*.swift \
  Tests/MeetingsTests.swift -o .build/meeting-tests
.build/meeting-tests
(cd .build && sh ../docs/rebuild/bench/fixture.sh)
.build/meeting-tests .build/britain.wav
```

Passed on Apple M2 with English (UK) installed. Tests covered checkpoint deduplication, reopened SQLite recovery, 13 seconds of synthetic PCM with exact frame counts, edits, phrase review, seven export formats including PDF text extraction, removal of temporary audio and permanent deletion. The optional media argument exercises real local recognition, a two-file batch and purge. It passed with both the synthetic British WAV and a locally generated H.264 MP4 with the same audio. No recorded meetings were used.

The first native empty-state inspection at 604 × 540 points found a clipped recording button and off-centre action group. A second render confirmed that the complete label and both actions fit after adopting an intrinsic-width button row. The Astryx EmptyState title, description and explicit next actions use native controls. The archive uses a single column of aligned rows and restrained dividers following the Unslop spacing, colour and hierarchy checks.

**Open gates.** Live device recording and permissions were not exercised. Validate both capture routes, interruption, simultaneous speakers, clock drift, dropped samples, storage exhaustion and long meetings on hardware. Fixed section boundaries may split words. There is no within-channel biometric diarisation, acoustic echo cancellation or guarantee of speaker identity. Transcript search currently uses in-memory filtering and the archive loads all meeting notes. Test very large libraries before release.
