# Rebuild decisions and checkpoints

## Ownership and build

The requested destination `kierantrestain/Justsayit2` had no refs. Empty root `084ad369d0322f7035625f3d5b486d6cc2fac94f` supplies a base for review. All product work belongs to `rebuild/native-2` in its linked worktree. The [original repository and all three heads](Baseline.md) were examined separately. The release decision belongs to this branch alone.

The compiler target is arm64 macOS 26. An older SDK lacks the on-device APIs used here. The app is one executable with Swift source modules grouped by ownership. Focused checks compile each group at its public seam. The CLI is a second executable. No third-party package manager, distribution weights or model licences are needed at runtime. No external package lock can be generated from an empty package set. The source inventory and system tool versions are the reproducibility boundary. A local VFS overlay masks the extra SwiftBridging declaration left by some command line tool upgrades, leaving system files intact.

## Architecture

- **Voice** owns a turn ID, captured settings, input tap, conversion, adaptive endpoint and finalisation. Cancellation invalidates results before closing the stream. **Session** snapshots writing rules at start. A single capture lock excludes concurrent microphone sessions.
- **Delivery** binds process, focused window, field and range. Optional accessibility flags can be explicitly unsupported on native text areas. Transport errors fail closed. AX selected-text mutation targets the captured element. No automatic clipboard writes or keyboard submissions. A failed precondition may create a one-use recovery for the original application. A failed dispatch has unknown outcome and never grants a retry.
- **Writing** stores versioned corrections, explicit app profiles and English command grammar. **Intelligence** handles separate, reviewed transformations. Dictation cannot trigger the provider client. **Automation** accepts local formatting only.
- **Library** owns SQLite transactions, migrations, full-text indexing and password-protected history export. **Meetings** owns consent, media retention and transcript records. A meeting pins its language when started. User-requested deletion uses the durable namespace even if a catalogue record cannot decode.
- **Desktop** assembles native views, global keyboard events, the non-activating capsule and menu bar controls. The capsule uses the visible bounds and safe area of the display under the pointer. The meter draws actual RMS observations. Reduced motion uses a single level bar.

## Foundation evidence

The first branch commit `bc98eec` established [AGENTS.md](../../AGENTS.md) and [CLAUDE.md](../../CLAUDE.md) before application code.

- [Matt Pocock skills at 26fa27a](https://github.com/mattpocock/skills/tree/26fa27ad68141638ee4bc87a99b37dbca79a13da/skills/engineering) supplied the public-seam design, red–green loop, diagnostic reproduction and parallel standards and spec review. Examples include the SQLite reopen test exposing a symlink in temporary directory paths, converter tests exposing a dropped audio tail and a native selection test exposing silent overwrites. Reproduction led to canonical database paths, draining the converter, and checking consent and selection at dispatch.
- [REA 7.0.0](https://github.com/morluto/rea/tree/a1121b34b9c151351926d53649fb1f341148004f) directed repository analysis toward source trees, supplied a [shipped bundle inventory](Baseline.md), and inspected the [two VAD artefacts](Research.md). Findings led to local asset management, a bounded speech stream, direct AX insertion and source-grounded meeting excerpts.
- The installed [Meta Astryx](https://github.com/meta/astryx) package identifies Meta Open Source and the canonical repository in its package manifest. The CLI and Core 0.7.17 build query for desktop dictation returned settings-sidebar. AppShell, SideNav, EmptyState and FormLayout informed the persistent navigation, editable rows and actionable empty states. The controls use AppKit and SwiftUI.
- The installed [Unslop skill](https://github.com/heydamir/unslop/tree/896748a3220f50b16070b065941d9abba9e9b4f3) by Damir Sokolovsky, CC BY 4.0, matched the remote HEAD. We used its visual audit order and the reference tokens. Both local design sources were present and traceable. No separate organisation approval record was identified.

## Native visual review

The product lets a writer dictate without leaving an editor. Its character is quiet and precise. The visual references are a recorder and a notebook. A sea-green control marks the main action. Paired keycaps give the interaction a consistent signature.

The first native pass showed an indistinct recording button, repeated hold instructions, a harsh sidebar rule and two dark captures despite requesting different themes. The second pass applied aligned 4-point spacing, a single accent, SF Symbols, clearer first-use copy, system type and consistent sidebar rows. The main action uses an explicit contrasting fill. Shortcut rows cover distinct actions. The icon draws a voice mark at each native size. The screenshot harness sets the app appearance explicitly. Empty dictionary search and meeting buttons were corrected in focused renders. Animation follows input and respects reduced motion.

[Light Home](screens/Home.png) · [Dark Home](screens/Home-dark.png) · [History](screens/History.png) · [Dictionary](screens/Dictionary.png) · [Modes](screens/Modes.png) · [Snippets](screens/Snippets.png) · [Meetings](screens/Meetings.png) · [Models](screens/Models.png) · [Settings](screens/Settings.png)

## Build 2

See [the workflow decisions, trade-offs and repeatable checks](Build2.md). The additional captures show [voice note transcription](screens/VoiceNote.png) and [keyboard search](screens/Search.png).
