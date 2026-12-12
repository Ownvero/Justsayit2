# Meeting recording and file transcription

Recording requires a fresh confirmation for each meeting. Microphone capture uses AVFoundation. Enabling Mac audio uses a ScreenCaptureKit stream with separate microphone and system channels. The capture delegate subscribes only to audio. System audio may include notifications and the microphone can pick up echoes. Headphones are preferable. Channel names identify recording sources. Several people can share one channel.

## From conversation to notes

1. Search meetings by title, speaker, phrase, saved text, owner or due date. An excerpt match opens in the transcript with the surrounding lines visible. Use ⌘F, Return or the arrows to move through matching excerpts. A match in the notes alone opens the saved item.
2. Choose the pencil to correct an excerpt. Reuse a speaker name from the same meeting or type a new one. The optional rename applies to every current excerpt with the exact previous label, with the affected count shown before saving. It leaves all other text unchanged.
3. Use the plus beside an excerpt to create a decision or action. Rewrite the note alongside the source text. Owners and due dates are optional text fields. Use the checkbox to track completion. Choose the pencil on a note to change or delete it. The transcript remains available.
4. In Notes, select the time to jump to the linked excerpt. Play appears only if you chose to keep audio. Playback schedules only the source frames in the selected section, using [AVAudioPlayerNode](https://developer.apple.com/documentation/avfaudio/avaudioplayernode/schedulesegment(_:startingframe:framecount:at:completioncallbacktype:completionhandler:)). The timestamps come from recognition and can be imprecise.
5. **Copy notes** and **Export → Meeting notes** use the same plain text. They include the meeting title, saved decisions and actions, completion, any owner or due text, current speaker labels and source times. An unfinished recording or transcription is marked incomplete. Only choose Copy if the contents are appropriate for the system clipboard. Rename the meeting in the options menu before sharing if the original file name is sensitive.

Review excerpts uses English phrase matching. Sample excerpts are drawn from the beginning, middle and end of the eligible text. Both are suggestions that require human review. Only saved items appear in shared notes. Saved wording remains independent of later transcript edits. The source link follows the stable excerpt identifier across corrections and reopening. No external editing service, speaker identification or reminder scheduling is involved.

## Recovery and privacy

- One capture lock excludes concurrent dictation. A serial queue closes PCM files about every twelve seconds and preserves offsets from sample timestamps. Recognition runs one section at a time with the locally installed Apple speech language. Audio waits on disk when recognition falls behind. Recording stops on reported session failure, sleep, low disk space or an explicit stop.
- Import accepts up to 50 local files per batch, decoding each first audio track to 16 kHz mono in bounded buffers. Each section spans up to about two minutes. No video is retained. Cancelling while the import is still decoding discards the incomplete local copy. Cancelling transcription preserves the pending sections for Resume. Reimport the original to finish a partially decoded file after a crash.
- The meeting catalogue uses one versioned record per meeting in the shared SQLite library. The app commits processed file names and timed lines together before removing temporary audio. On reopening it discovers unprocessed sections and cleans up previously committed temporary files. The last recording section can be incomplete following a crash.
- Retention is off by default. Playback requires choosing to keep audio. Delete removes the local meeting, including any pending files. The original import stays untouched. Meeting data is separate from dictation history and its backup policy. Unfinished audio remains locally until processed or explicitly deleted. Disk encryption is a separate system setting.
- Recordings and import batches keep their initial language across sections and restarts. Earlier unfinished records without a stored language show the chosen language on Resume. Missing language assets leave pending audio untouched. Delete all removes the meeting audio directory and meeting records independently of catalogue decoding, including orphan files. This operation is unavailable during processing.
- **Export → Transcript** writes the full transcript separately in TXT, Markdown, PDF, CSV, JSON, SRT or WebVTT. Shared exports may contain sensitive content.

## Verification

The meeting tests first failed on absent checkpoint, editing, writer, library and batch interfaces. Each capability was exercised after implementation. Run from the repository root with a Swift 6.2 toolchain and a macOS 26 SDK.

```sh
mkdir -p .build
Scripts/swiftc -parse-as-library -lsqlite3 Sources/Library/LocalStore.swift \
  Sources/Library/CaptureLock.swift Sources/Voice/Recognition.swift \
  Sources/Voice/VoiceSettings.swift Sources/Meetings/*.swift \
  Tests/MeetingsTests.swift -o .build/meeting-tests
.build/meeting-tests
.build/meeting-tests --layout
(cd .build && sh ../docs/rebuild/bench/fixture.sh)
.build/meeting-tests .build/britain.wav
```

Passed on Apple M2 with English (UK) installed. Tests covered checkpoint deduplication, reopened SQLite recovery, 13 seconds of synthetic PCM with exact frame counts, edits, phrase review, seven export formats including PDF text extraction, removal of temporary audio and permanent deletion. The optional media argument exercises real local recognition, a two-file batch and purge. It passed with both the synthetic British WAV and a locally generated H.264 MP4 with the same audio. No recorded meetings were used.

Regression checks reproduced an incomplete purge after a corrupt row and a language change during a batch. Both passed after fixing the durable purge and language snapshot. The meeting tests initially failed on missing note, finder and playback interfaces. The suite now checks rejection of unlinked notes, source-preserving edits, completed actions, owner search, speaker changes, reopening, deletion, exclusion of unsaved suggestions and exact audio frame boundaries. A 125 ms synthetic excerpt at 16 kHz spans 2,000 frames starting at frame 4,000. Playback clamps a longer final excerpt at the end of the file.

The first native empty-state inspection at 604 × 540 points found a clipped recording button and off-centre action group. An intrinsic-width button row fixed both. The Astryx empty state, editable lists and labelled fields use native controls. The layout flag renders the empty state, archive, transcript and dark notes view at 700 × 550 points in `.build/tests/meeting-layouts`. It uses a fresh temporary catalogue with placeholder labels. Unslop review found the selected row alone made the matched phrase hard to locate. The second render showed the matched text highlighted within row 14, surrounding context visible, and the source time and completion controls visible in Notes.

**NO-GO for release.** Live recording, output-device playback, permissions and the full interactive sharing flow still need hands-on verification. Validate both capture routes, interruption, simultaneous speakers, clock drift, dropped samples, storage exhaustion and long meetings on hardware. Fixed section boundaries may split words. There is no within-channel biometric diarisation, acoustic echo cancellation or guarantee of speaker identity. Transcript search currently uses in-memory filtering and the archive loads all meeting notes. Test very large libraries before release.
