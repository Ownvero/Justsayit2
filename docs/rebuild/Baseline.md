# Legacy investigation and baseline, 12 December 2026

The build destination is the separate Justsayit2 repository. This review used a read-only clone of the legacy product. No checkout, preferences, meeting library, audio or installed app was replaced.

## Evidence

All remote heads at inspection, compared as source trees against main.

| Branch | Commit | Observations |
|---|---|---|
| main | [0c3253299f7194f068f1b5a806bb435dfef38ac0](https://github.com/Ownvero/Justsayit/tree/0c3253299f7194f068f1b5a806bb435dfef38ac0) | FluidVoice lineage, 1.6.13. Baseline for the measurement below. |
| codex/just-say-it-cleanup | [33783542a78f6e093d5b93bbd38fd6e6070479d8](https://github.com/Ownvero/Justsayit/tree/33783542a78f6e093d5b93bbd38fd6e6070479d8) | Ten changed files. Includes noninteractive Keychain access, provider updates, Ollama warmup and tests. Keep credential access deliberate and out of the recording path. |
| compliance/product-licensing-20261202 | [d23081794e3b9d992d4dc009b9ed71f319069cf9](https://github.com/Ownvero/Justsayit/tree/d23081794e3b9d992d4dc009b9ed71f319069cf9) | Six changed files. Includes licence audits, lockfile inventory and packaging changes. Treat source delivery and notice reconciliation as release gates. |

[REA](https://github.com/morluto/rea/tree/a1121b34b9c151351926d53649fb1f341148004f/.agents/skills/reverse-engineer-anything) routes ordinary source analysis to repository tools. We used Git tree and branch comparisons, followed by static bundle inspection with Node 22.23.4 and `npx -y rea-agents@7.0.0 inspect-desktop-application "$APP" --json`. The summary examined 113/113 entries within its view. The inventory digest was `80ee7c326f5064371eff047f29e352372258d844eb864de837619ce3d55936e6`. It covers retained observations only. The bundle plist reported 1.6.13 (34). The helper's help text listed read-only meeting commands. Neither establishes source equivalence. No private sessions were opened.

## Architecture and consequences for the rebuild

File references below are relative to [Sources/Fluid](https://github.com/Ownvero/Justsayit/tree/0c3253299f7194f068f1b5a806bb435dfef38ac0/Sources/Fluid). The observations apply to the pinned tree.

- AppDelegate, ContentView, UI, Views and Services/AppServices combine menu, window, overlay and hotkey lifetimes. AudioStartupGate delays hardware access during first layout. Keep microphone acquisition separate from view initialisation.
- Services/ASRService combines leases, streamed and final tasks, device route resets, buffer handoff and stop invalidation. DirectCoreAudioInput, BoundedAudioHardwareQueue and AudioBufferConverter address device format and callback pressure. Separate ownership of capture, cancellation and final delivery. Reject stale results.
- TranscriptionProvider supports final, streaming, file and word timing calls. Model paths include Parakeet, Nemotron, Whisper and Apple. AppleSpeechProvider allows remote fallback. AppleSpeechAnalyzerProvider uses a fresh local analyzer and a converter for each recording path. Prefer installed local speech assets and disclose missing languages. Do not inherit debug output containing transcript content.
- DictationAppSession, DictationContextCapture, DictationTargetPolicy, PasteDeliveryCoordinator, PreservedPasteboardSnapshot and PasteVerifier handle focus, temporary clipboard ownership and uncertainty after dispatch. Avoid silently following changed focus. Do not replay an ambiguous insertion.
- TextNormalization protects code and links. DictationAIPostProcessingGate selects configured providers. Commands, rewrite and spoken send are separate services. Preserve original text, isolate grammar and omit automatic submission.
- [DictionaryTransferService](https://github.com/Ownvero/Justsayit/blob/0c3253299f7194f068f1b5a806bb435dfef38ac0/Sources/Fluid/Services/DictionaryTransferService.swift) exports replacement arrays with from, to and optional caseSensitive, plus customWords containing strings or text and weight objects. Test user-initiated import with synthetic fixtures. Leave user settings, learned audio, pronunciation records and correction archives alone.
- Persistence separates KeychainService from SettingsStore, SQLite history, search, audio history, file transcripts and backup. Retain separate app identity and storage. LocalAPI uses Hummingbird when enabled. Keep network listeners off by default.
- MeetingSessionCoordinator arbitrates exclusive recording, acoustic capture, processing and interruption. A chunk ledger, synchronisation, echo handling, diarisation, playback, summary and transcript exporter are separate concerns. Preserve explicit consent and time offsets. A channel label is weaker evidence than an identified speaker.
- [Package.swift](https://github.com/Ownvero/Justsayit/blob/0c3253299f7194f068f1b5a806bb435dfef38ac0/Package.swift) references vendored WebRTC, a speech wrapper, FluidAudio, updater, UI, network and embedded data packages. Do not carry this dependency graph, updater or model feed into the new runtime.

## Real on-device inference baseline

The legacy GUI requires full Xcode to rebuild. This Mac has Command Line Tools. We compiled two unchanged production files from main in isolation. The harness provides a fixed locale, empty alignment metadata types and a silent logger. The provider, conversion, preparation and recognition are real. No microphone or private data was used.

| Measurement | Legacy AppleSpeechAnalyzerProvider |
|---|---|
| Host | Apple M2, 8 GiB, macOS 27.2.1 (26B131), Swift 6.2.3, arm64, optimised |
| Provider preparation / first inference | 15.26 ms / 737.01 ms |
| Warm median / p95 / max | 110.19 / 139.46 / 175.86 ms, 21 calls, nearest rank |
| Warm word errors | 0 of 224 reference tokens, 32 unique fixture positions repeated seven times |
| Warm key terms retained | 63 of 63 checks including names, places, days and negation |
| Harness wall / user CPU / system CPU | 3.65 / 0.13 / 0.08 seconds |
| Maximum resident size | 19,496,960 bytes for the harness process, excludes speech daemons |

The first inference starts in a fresh process with installed assets. OS caches were not flushed. Timing excludes reading the files, device startup, formatting and insertion. The three synthetic 16 kHz mono clips use UK and US voices. The third includes seeded Gaussian noise at a nominal +12 dB SNR. Word errors use Levenshtein distance over lowercased runs of letters. The key term metric counts presence, independent of order. This tiny smoke corpus cannot establish accent coverage or population accuracy. Energy, complete application memory, activation, real-user error rates and insertion success remain unmeasured.

Reproduce from this document's directory on macOS 26 or later with English (UK) already installed, Daniel and Samantha voices, Python 3 and a read-only clone of the legacy commit. Keep the benchmark external to the app. Paths in the example must be absolute.

```sh
set -eu
test "$(git -C "$LEGACY" rev-parse HEAD)" = 0c3253299f7194f068f1b5a806bb435dfef38ac0
here="$PWD"
cd "$(mktemp -d)"
sh "$here/bench/fixture.sh"
"$here/../../Scripts/swiftc" -O \
  "$LEGACY/Sources/Fluid/Services/AppleSpeechAnalyzerProvider.swift" \
  "$LEGACY/Sources/Fluid/Services/TranscriptionProvider.swift" \
  "$here/bench/BaselineRunner.swift" -o baseline
/usr/bin/time -l ./baseline
```

After the preparation line, each row gives run number, clip index, milliseconds, edit distance, reference length and retained terms. Exclude row zero from warm statistics. Generate audio locally and use the same files for both runs.

## Licence and distribution review

[Legacy README](https://github.com/Ownvero/Justsayit/blob/0c3253299f7194f068f1b5a806bb435dfef38ac0/README.md) credits Altic and FluidVoice contributors and dates fork changes to 21 November 2026. Retain that provenance. The [GPLv3 text](https://opensource.org/license/gpl-3.0), particularly §§1 and 4–6, sets conditions for distributing covered code. Preserve notices, licence and warranty statements. Mark modifications and dates, retain appropriate interactive legal notices where required and license covered modified works accordingly. For binaries provide complete matching corresponding source, including required build and installation scripts, by a permitted method. Check installation information duties if a qualifying User Product transfer is involved. A paid copy still carries recipient rights. Rewriting alone is insufficient evidence of rights clearance.

The [legacy commercial audit](https://github.com/Ownvero/Justsayit/blob/d23081794e3b9d992d4dc009b9ed71f319069cf9/COMMERCIAL-LICENCE-AUDIT.md) inventories 38 Swift pins and a separately downloaded binary. Its unresolved items include exact CTranscribe buildable source, embedded notices and model and asset permissions. This does not clear or inventory a different product. Review the actual shipping package against its source, bundled licences, rights to the name and artwork, third-party components and model-specific redistribution terms. Keep Apple-managed speech assets outside the app. No redistribution rights for model weights are asserted. This is an engineering checklist and requires release-specific rights review.
