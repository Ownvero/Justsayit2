# Just Say It 2

A native macOS dictation and meeting transcription app. Speak into a supported text field, or dictate on Home and review the result before copying. Recognition uses Apple Speech on this Mac. There is no account, bundled model, analytics service or required API key.

**Development build 2 · Release NO-GO**

The application has run on an Apple M2. Developer ID distribution, microphone and device coverage, speaker identification and broad editor compatibility remain open. See the [verification register](docs/rebuild/Verification.md).

![Just Say It 2 Home in light appearance](docs/rebuild/screens/Home.png)

## Build and run

Use an Apple Silicon Mac running macOS 26 or later with Swift 6.2 and the macOS 26 SDK. The build uses Apple command line tools. There are no external packages to fetch.

```sh
git clone --branch rebuild/native-2 https://github.com/kierantrestain/Justsayit2.git
cd Justsayit2
Scripts/build
open "dist/Just Say It 2.app"
```

This makes a local ad hoc build. The app has a separate identifier and stores its library in `~/Library/Application Support/JustSayIt2`. It does not replace Just Say It 1.x. The [legacy baseline](docs/rebuild/Baseline.md) is read-only.

## First dictation

1. Open **Models**. English (United Kingdom) is the default. Choose an installed language or explicitly request the Apple download.
2. On **Home**, click **Start dictation**, allow microphone access, speak when the app says Listening and click **Finish**. The result stays on Home. Dictation history starts off.
3. For direct insertion, allow Accessibility in System Settings. Place the cursor in a supported field without selecting any text. Hold **Control + Option + Space**, speak and release. Press **Escape** to cancel.

| Control + Option and… | Behaviour |
|---|---|
| Space | Hold to speak |
| D | Start or finish dictation |
| H | Stop after a pause |
| E | Start or finish a voice command |
| R | Preview a rewrite of the selection |
| I | Review a held result at a fresh cursor in the original app |
| F | Start or finish a Retake at the original cursor |
| Return | Confirm a pending edit |

Change the modifier pair in Settings. Existing selections are protected against ordinary dictation. Explicit editing commands include “uppercase”, “replace selection with…”, “delete selection” and “undo”. The command grammar is English. Undo and redo require a supported English Edit menu. There is no send command or clipboard paste fallback. If an app rejects an edit, check the field before manually copying a result from Home.

## When the words need work

- **Say it again.** Leave the cursor after a direct insertion. Within two minutes, press **⌃⌥F**, speak the replacement and press **⌃⌥F** again. Compare the two versions in the floating panel. Press **⌃⌥Return** to apply it or **Esc** to keep the original. Retake checks that the app, window, field, cursor and inserted text still match. Some editors cannot provide these checks.
- **Teach a spelling.** Choose **Edit and refine…** on Home. Correct a name in the right column. For eligible changes you can approve a dictionary rule and undo it. The original transcript stays visible.
- **Pick up a voice note.** Drop a local audio file of up to five minutes on Home. Review the result and copy the version you want. The original file stays where it is. Use Meetings for longer files or video.
- **Find it again.** Press **⌘K** in the app to change mode, open a page, copy a snippet, find a term, review a saved dictation or jump to a meeting excerpt. Arrow keys change the selection. Return chooses it.
- **Trace a decision.** Save an action or decision from a transcript line in Meetings. Add an owner or deadline, mark progress and click the time to check the source. Keeping meeting audio also enables excerpt playback.

[Voice note](docs/rebuild/screens/VoiceNote.png) · [Search](docs/rebuild/screens/Search.png) · [Build 2 evidence and limitations](docs/rebuild/Build2.md)

## Your data

- **Cursor spacing** and **live words in the floating recorder** start off. Enabling spacing permits a one-unit check on either side of the cursor in eligible modes. Retake checks the previous insertion only when requested.
- **History** is opt-in. Use Settings to limit retention, delete saved text or create a password-encrypted history archive. Audio from ordinary dictation is discarded. History backups exclude meetings, dictionary and settings.
- **Dictionary and Snippets** accept reviewed file imports. Export your old dictionary as JSON to migrate it. [Writing and editing](docs/rebuild/Writing.md) describes the format and privacy controls.
- **Meetings** requires confirmation for each recording. Include Mac audio only with permission. Keeping audio enables playback. Unprocessed sections remain available for recovery until transcribed or deleted. [Recording, media import and exports](docs/rebuild/Meetings.md)
- **Optional editing** only uses an external provider after setup and confirmation of a specific draft. **Local automation** is off at launch. [Authenticated loopback API and CLI](docs/rebuild/Automation.md)

## Engineering

```sh
Scripts/test
Scripts/test --native
JSI_SYNTHETIC="$PWD/.build/fixtures/britain.wav" Scripts/snapshots
Scripts/distribute 2.0.0 --preflight
```

The native suite needs the English (UK) model, Daniel and Samantha system voices, Python 3, a graphical login and Accessibility access for the runner. It opens a disposable synthetic editor and briefly registers shortcuts. Run with the app closed. No microphone or personal recordings are used. Screenshots use a separate build and a temporary empty library. Distribution preflight needs a clean Git checkout and jq.

Read the [decisions and visual review](docs/rebuild/Decisions.md), [research ledger](docs/rebuild/Research.md), [recognition measurements](docs/rebuild/Voice.md), [test results and open gates](docs/rebuild/Verification.md) and [release procedure](docs/rebuild/Release.md).

## Licence

[GNU GPL version 3](LICENSE). See [attribution](Resources/NOTICE.txt) and [source inventory](Resources/sbom.spdx.json). This independent implementation recognises the original project’s FluidVoice lineage. Redistributors should review the matching source, notices and release-specific rights before distributing binaries.
