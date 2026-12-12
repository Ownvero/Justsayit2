# Local recognition evidence

## Decision and scope

On macOS 26 or later use the installed [Apple SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber) through [SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/). It produced local, time-indexed results on this Mac without a credential, user recording or bundled model. A separate [Whisper tiny.en trial](Whisper.md) measured CPU and Metal performance on the same fixtures. Asset installation is an explicit action in Models via [AssetInventory](https://developer.apple.com/documentation/speech/assetinventory). macOS owns downloads, integrity and retention. The app checks exact installed language tags on every turn, allows cancelling a request and offers another attempt. It cannot report a content checksum or guarantee byte-range resume. Unsupported hardware and missing locales fail closed.

A microphone turn owns one input tap, one converter, a queue of at most 64 buffers and an analyser with while-in-use retention. The signal meter uses Accelerate RMS. An adaptive floor controls the hands-free endpoint without trimming low-level speech. Overload aborts the turn. Cancellation invalidates stale results and clears the preview. A route change or sleep interrupts recording and retains the latest preview for recovery. The next turn reacquires the system input. Dictation stops after ten minutes. Startup after permission and finalisation each have a 15-second timeout. Files use the analyser’s direct file reader and retain timed final segments in memory.

Profiles adjust one model’s reporting and pause detection. Fast requests faster responses. Balanced shows incremental revisions. Accurate suppresses volatile output and allows a longer pause. Custom changes these controls independently. No profile is proven more accurate. Dictionary hints use the framework's contextual strings, up to 100 entries with at most 100 characters each. The effect on recognition is unmeasured.

The Models pane follows Astryx’s settings-sidebar and Field guidance with in-place edits, a single active language, actionable installation feedback and system-labelled controls. The short labels, separator and single accent reflect the Unslop review criteria.

## Local measurement on 12 December 2026

Same Apple M2, macOS 27.2.1, installed en-GB model, 16 kHz synthetic inputs and scoring protocol as the [legacy baseline](Baseline.md). The new harness feeds preloaded PCM through the production conversion, stream and analysis path without real-time pacing. It times analyser creation, availability checks, input conversion, recognition and finalisation. The baseline timed its provider after separate 15.26 ms preparation. Each row is a fresh process with OS caches intact. Each warm run has 21 calls. The custom row uses unchanged defaults.

| Profile | First ms | Warm median ms | Warm p95 ms | User / system CPU s | Peak harness RSS bytes |
|---|---:|---:|---:|---:|---:|
| Legacy | 737.01 | 110.19 | 139.46 | 0.13 / 0.08 | 19,496,960 |
| Balanced | 889.82 | 129.04 | 169.84 | 0.28 / 0.12 | 19,529,728 |
| Fast | 783.28 | 140.57 | 174.10 | 0.25 / 0.08 | 19,693,568 |
| Accurate | 273.34 | 122.79 | 169.42 | 0.16 / 0.04 | 19,890,176 |
| Custom | 646.98 | 138.07 | 185.90 | 0.29 / 0.08 | 19,611,648 |

Every row had 0 errors in 224 warm reference words and 63 of 63 key terms present across repetitions of just three short synthetic clips. Balanced had 30.38 ms higher warm p95 than legacy on this run. The timing omits microphone startup, end-of-speech detection, writing and insertion. CPU and memory omit system speech processes. No energy or physical microphone measurements were made. Do not use these figures as evidence for live dictation latency or release.

## Reproduce from the repository root

Install English (UK) in Models first. Use the same directory of locally generated fixtures as the baseline. Generating the fixtures requires Daniel and Samantha system voices and Python 3.

```sh
set -eu
mkdir -p .build/fixtures
(cd .build/fixtures && sh ../../docs/rebuild/bench/fixture.sh)
for suite in VoiceSignal VoiceState VoiceCheck VoiceBenchmark; do
  Scripts/swiftc -O Sources/Voice/*.swift "Tests/$suite.swift" -o ".build/$suite"
done
.build/VoiceSignal
.build/VoiceState
.build/VoiceCheck .build/fixtures/britain.wav
for profile in Balanced Fast Accurate Custom; do
  /usr/bin/time -l .build/VoiceBenchmark .build/fixtures "$profile"
done
```

The signal test exposed a converter tail loss. Draining the converter with normal priming recovered 3,200 frames from two 4,800-frame stereo blocks at 48 kHz. The inference test covers timed file input, streaming, queue exhaustion, non-file URLs and unavailable locales. The lifecycle test exercised 1,000 synchronous start/cancel pairs before permission, with zero final callbacks. Real recording cycles, Bluetooth and USB changes, sleep, natural accents, other languages, asset recovery, network observation, energy, memory pressure and end-to-end editor delivery remain open.
