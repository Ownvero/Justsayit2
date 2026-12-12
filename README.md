# Just Say It 2

A native macOS dictation and meeting transcription app. Speak into a supported text field, or dictate on Home and review the result before copying. Recognition uses Apple Speech on this Mac. There is no account, bundled model, analytics service or required API key.

**Development build · Release NO-GO**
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
| Return | Confirm a pending edit |

Change the modifier pair in Settings. Existing selections are protected against ordinary dictation. Explicit editing commands include “uppercase”, “replace selection with…”, “delete selection” and “undo”. The command grammar is English. Undo and redo require a supported English Edit menu. There is no send command or clipboard paste fallback. If an app rejects an edit, check the field before manually copying a result from Home.

## Your data

- **History** is opt-in. Use Settings to limit retention, delete saved text or create a password-encrypted history archive. Audio from ordinary dictation is discarded. History backups exclude meetings, dictionary and settings.
- **Dictionary and Snippets** accept reviewed file imports. Export your old dictionary as JSON to migrate it. [Writing and editing](docs/rebuild/Writing.md) describes the format and privacy controls.
- **Meetings** requires confirmation for each recording. Include Mac audio only with permission. Keeping audio enables playback. Unprocessed sections remain available for recovery until transcribed or deleted. [Recording, media import and exports](docs/rebuild/Meetings.md)
- **Optional editing** only uses an external provider after setup and confirmation of a specific draft. **Local automation** is off at launch. [Authenticated loopback API and CLI](docs/rebuild/Automation.md)

## Engineering

```sh
Scripts/test
Scripts/test --native
Scripts/snapshots
Scripts/distribute 2.0.0 --preflight
```

The native suite needs the English (UK) model, Daniel and Samantha system voices, Python 3, a graphical login and Accessibility access for the runner. It opens a disposable synthetic editor and briefly registers shortcuts. Run with the app closed. No microphone or personal recordings are used. Screenshots use a separate build and a temporary empty library. Distribution preflight needs a clean Git checkout and jq.

Read the [decisions and visual review](docs/rebuild/Decisions.md), [research ledger](docs/rebuild/Research.md), [recognition measurements](docs/rebuild/Voice.md), [test results and open gates](docs/rebuild/Verification.md) and [release procedure](docs/rebuild/Release.md).

## Licence

[GNU GPL version 3](LICENSE). See [attribution](Resources/NOTICE.txt) and [source inventory](Resources/sbom.spdx.json). This independent implementation recognises the original project’s FluidVoice lineage. Redistributors should review the matching source, notices and release-specific rights before distributing binaries.
