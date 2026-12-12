# Verification and feature register

**12 December 2026 · NO-GO for release.** This branch is for development review. Keep the existing application and the production repository intact.

Apple M2, 8 GiB, macOS 27.2.1, Swift 6.2.3, macOS 26.2 SDK. The comparison used synthetic inputs. No private meeting, customer dictionary, microphone recording or real API secret was used.

[Build 2 changes, checks and limitations](Build2.md) · [Local voice note](screens/VoiceNote.png) · [Search](screens/Search.png)

## What works and what remains

| Area | Implementation and observations | Limit or next gate |
|---|---|---|
| Repository | Empty base in Justsayit2. Original [three heads, attribution and licence review](Baseline.md). [Ten source projects, commercial workflows and model inspection](Research.md). | Complete release-specific licence review. No legacy source or model redistribution. |
| Capture | AVAudioEngine, format conversion, adaptive endpoint, partial and final recognition, sleep and route interruption, cancellation. Stereo conversion, silence, overload and lifecycle tests passed. | Obtain live consent and test actual USB, Bluetooth, AirPods, input switching and sleep/wake. Recovery retains available text and starts a fresh turn. |
| Models | Apple on-device speech with four profiles and installed-language checks. [Apple results](Voice.md) and [Whisper CPU and Metal comparison](Whisper.md). | Profiles adjust one recogniser. No in-app Whisper or Parakeet engine. Apple manages downloads. No independent asset hash, byte-range resume or memory bound on the Apple service. Benchmark Parakeet, Nemotron, other languages and energy. |
| Dictation | Global hold, toggle, hands-free, command, rewrite, Retake and retry shortcuts. Three modifier combinations. Default registrations, Esc and confirmation succeeded. | No arbitrary per-action key recording. Validate activation, permissions, cancellation and finish on physical microphones. |
| Delivery | Direct AX write after process, window, element and range validation. A synthetic WAV passed through the real speech engine, formatter and a separate native editor. The editor entered a protected field only following the expected replacement. Changed selection, unconfirmed selection and duplicate write were refused. Clipboard change count stayed fixed. | One controlled editor cannot establish application coverage. Unsupported fields fail closed. Fresh retry requires a matching app, empty selection and explicit review. No retry on ambiguous dispatch. Confirm with real browser, Office, messaging and IDE windows. |
| Writing | [Modes, app overrides, templates, dictionary, phonetic review, snippets, CSV/JSON and commands](Writing.md). Synthetic migration, plural aliases, negation, commitments and provider contract checks passed. Histories keep original and edited versions when enabled. | English grammar is limited. Cursor spacing is optional and limited to one UTF-16 unit per side. Site-level routing, background dictionary synchronisation and visual context are absent. No live Apple Intelligence, Translate, provider or authenticated Keychain trial. |
| Meetings | [Consent, two capture channels, timestamps, playback, checkpoint recovery and editing](Meetings.md). Synthetic WAV and MP4 import, batch transcription, language pinning, reopen, seven export formats and purge tests passed. | Source channels and manual speaker edits only. No automatic identity separation within a channel. Live microphone and Mac audio synchronisation, extended calls, interruption and recovery on real hardware need testing. Last in-progress section is vulnerable to a crash. |
| Privacy | SQLite v2 with FTS5 and secure deletion, opt-in retention, AES-GCM history export with salted PBKDF2, authenticated loopback and CLI. Wrong key, modified data, repeated restore, catalogue corruption and deletion tests passed. [Automation](Automation.md) starts disabled. | Backup only covers dictations. OS snapshots, copied exports and physical flash erasure are outside these controls. No claim of audited zero network activity or encryption of the live database. |
| Design | [All eight native panes and captures](Decisions.md), responsive audio meter, reduced-motion path, appearance and shortcut controls. | Complete VoiceOver, increased contrast, keyboard traversal and physical multi-display, notch and scaling matrix. |
| Packaging | Ad hoc development app and CLI, explicit source inventory, checksum script, clean-archive packaging and signed manifest tooling. Disposable-key tests reject replay, product mismatch, altered image and altered manifest. [Release runbook](Release.md). | No Developer ID identity available. Hardened microphone entitlement, notarisation, Gatekeeper, signed update installation and release download remain unverified. No installer or update has been published. |

## Acceptance measurements

| Gate | Result | Decision |
|---|---|---|
| Warm activation under 150 ms | No timed microphone acquisition | Open |
| Short delivery p95 under 1.5 s | Recognition-only 21-call p95 was 169.84 ms Balanced and 139.46 ms legacy. The new measurement includes converter and setup work. | Open. Investigate the regression. |
| 99.9% delivery across supported apps | One controlled native test plus 1,000 logical destination and duplicate checks | Open |
| No wrong target or duplicate | No such event in these tests. Real focus and app matrix still pending. | Open |
| 1,000 repeated recordings | 1,000 full synthetic recognition cycles, plus 1,000 pre-permission start/cancel cycles. No 1,000-cycle hardware run. | Partial |
| Offline and privacy | Real recognition from installed assets. Loopback, wrong-key, rate-limit, replay and tamper checks passed. No hosted provider call. | Repeat with external networking disabled and audit egress. |
| Recognition quality | The three synthetic clips contain 32 unique reference positions in aggregate. Scores in [Voice](Voice.md) and [Whisper](Whisper.md). | Collect representative consented accents, names, dates, multilingual speech and ambient noise before generalising. |

### Repeated inference

The longer run used one fresh call and 1,000 warm calls, alternating the same UK, US and noisy UK fixtures. Median 177.24 ms and p95 268.11 ms. Zero word errors in 10,668 repeated reference words. All 3,000 repeated target terms present. Process user/system time 17.06/3.90 seconds and peak RSS 18,792,448 bytes. The wall clock was 188.37 seconds. Other local build and benchmark jobs ran concurrently. This is a stability check. Use the matched short trials for comparison.

```sh
Scripts/test --native
Scripts/swiftc -O -whole-module-optimization -parse-as-library Sources/Voice/*.swift Tests/VoiceBenchmark.swift -o .build/long
/usr/bin/time -l .build/long .build/fixtures Balanced 1000
```

## Defect log

| Defect | Outcome |
|---|---|
| Retake expired during capture and could append new text | A native controller regression failed before the fix. The new text now stays on Home. |
| Delayed speech setup could lose a short turn | Capture before setup, drain on release and stop on overflow. The first and last words survived an injected delay. |
| A large dictionary repeated index construction during formatting | Precompute on mutation or loading and check copies and decoded entries. See [timings](Writing.md). |
| Duplicate SwiftBridging declarations after an SDK upgrade | Build wrapper uses a process-local VFS overlay. |
| Temporary directory symlink rejected by SQLite NOFOLLOW | Resolve the directory before opening the database. Reopen test passes. |
| Resampler dropped trailing output | Drain at EOF. Stereo and endpoint checks pass. |
| AXEnabled absent on the native test editor | Accept explicit attribute non-support with positively writable selected text. Reject failed or malformed protection reads. |
| Same-length selection could be overwritten | Ordinary insertion refuses nonempty selection. A confirmed edit rereads the original before dispatch. |
| Timer-dependent stale-selection test | Test controls the fixture’s selection explicitly and waits for its secure-field transition. |
| Language changed mid-turn or between meeting segments | Snapshot settings and persist the meeting language. Reopen and old checkpoint tests pass. |
| Unreadable catalogue hid records from a delete-all operation | Purge by owned directory and key namespace independently of decoding. Regression covers unrelated data. |
| Ambiguous correction could remove a commitment | Restrict restart grammar and exercise modal verbs in writing checks. |
| Unavailable Escape registration | Fail before capture. Confirmed default registration in a separate process. |
| Release signing missing hardened audio input entitlement | Added an app-only entitlement and verification before submission. Signed behaviour remains untested. |

## Handoff

The next high-value check is a consented live run from key-down to verified text in a real target. Preserve a separate record of permission state, hardware, OS build, language, target version and failure reason. Capture timings and counts only. Keep the branch in draft while release gates are open.

## First integrated packaging checkpoint

The third native render included the recovery shortcut and captured Settings in light appearance. The optimised build completed. The extracted development ZIP passed SHA-256 and ad hoc signature checks. An AX smoke test launched its actual executable, found Start dictation on Home, navigated to Dictionary and found Add word. This check requires an English UI, installed en-GB model, the app closed and Accessibility for the test runner. It does not request microphone permission. Reproduce with `Scripts/build` followed by `Scripts/test-package` on a test account.

The offline release preflight rebuilt commit `85458c7` from a clean Git archive and passed its app, CLI, version, architecture, source inventory and manifest checks. `Scripts/dev-image` builds an ad hoc local disk image from a clean archive with corresponding source. The development image is unsuitable for public release. No Gatekeeper bypass or production signing is part of this process.

## First development image

`Scripts/dev-image` created a local arm64 disk image from `d3a98edbc967d50e717d4ee780402166de5d3927`. It contains the app, CLI, Applications link, GPL text, README, SPDX inventory and matching source archive. The image passed internal volume verification and SHA-256 rechecking after copying. We mounted it read-only, verified the app and nested helper signature structure, compared the archived session source, invoked CLI help and exercised Home → Dictionary in the mounted app. No public binary was uploaded.

The tested file was `Just-Say-It-2-dev-d3a98ed.dmg`, SHA-256 `618cc4785546767a84972297ef75bf00a67393a45352dc15e728f6a7f3eb5d01`. This identifies the local artifact. Rebuilding can produce different volume metadata and checksums.
