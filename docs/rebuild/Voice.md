# Local recognition evidence

## Decision and scope

On macOS 26 or later use the installed [Apple SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber) through [SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/). It produced local, time-indexed results on this Mac without a credential, user recording or bundled model. A separate [Whisper tiny.en trial](Whisper.md) measured CPU and Metal performance on the same fixtures. Asset installation is an explicit action in Models via [AssetInventory](https://developer.apple.com/documentation/speech/assetinventory). macOS owns downloads, integrity and retention. The app checks exact installed language tags on every turn, allows cancelling a request and offers another attempt. It cannot report a content checksum or guarantee byte-range resume. Unsupported hardware and missing locales fail closed.

A microphone turn starts one tap as soon as permission and the physical input allow. The installed-language check, model setup and audio format negotiation run after capture starts. Only local recognition is permitted. A quick release closes the producer while the analyser drains any retained frames. A release before permission or device startup cancels the attempt, so granting access late cannot start a new recording.

The raw queue owns at most 64 PCM packets, each limited to 128 KiB of sample capacity. This is at most 8 MiB of queued sample data, excluding object and system overhead. A 1,024-frame tap on 48 kHz input gives about 1.37 seconds of headroom if the consumer is stalled. macOS can choose a different packet size. Captured audio stays in memory. One reader converts packets to the format requested by the installed speech module on demand, then drains the filter. The analyser uses while-in-use retention. The signal meter uses Accelerate RMS. An adaptive floor controls the hands-free endpoint without trimming low-level speech. Overload aborts the turn. Cancellation invalidates stale results and clears the preview. A route change or sleep interrupts recording and retains the latest preview for recovery. The next turn reacquires the system input. Dictation stops after ten minutes. Startup after permission and finalisation each have a 15-second timeout. Files use the analyser’s direct file reader and retain timed final segments in memory.

Profiles adjust one model’s reporting and pause detection. Fast requests faster responses. Balanced shows incremental revisions. Accurate suppresses volatile output and allows a longer pause. Custom changes these controls independently. No profile is proven more accurate. Dictionary hints use the framework's contextual strings, up to 100 entries with at most 100 characters each. The effect on recognition is unmeasured.

The Models pane follows Astryx’s settings-sidebar and Field guidance with in-place edits, a single active language, actionable installation feedback and system-labelled controls. The short labels, separator and single accent reflect the Unslop review criteria.

## Capture before model preparation

The early-release test gates the real speech module until after the engine receives all 58 synthetic PCM blocks and two stop requests. It reuses the same source buffer throughout. The first and final words survived with one final callback. Tests also covered a late permission response, a cancelled turn’s stale route-change handler, double interruption, release without samples, oversized packets and a consumer that stalled during startup. Overload closed the device before the speech module was ready. The 1,000 immediate cancellation transitions still run separately before any permission request.

During development, constructing a Speech Analyzer input directly from unconverted 48 kHz stereo PCM triggered a native assertion. The queue now stores raw AVAudioPCMBuffer copies, converts to the negotiated format and only then creates AnalyzerInput. The regression check overwrites the tap buffer with silence, releases before connecting the converter and verifies that the original tone followed by silence survives conversion. An earlier overload test also exposed a microphone left running until setup finished. The queue now immediately signals the active turn to release the input, while stale turn identifiers cannot affect a new recording.

### Revised Balanced measurement, 12 December 2026

The input adapter supplied the same preloaded synthetic files as the baseline, without a physical microphone or real-time pacing. The complete engine run goes through VoiceEngine, tap buffering, the real Apple recogniser and the final callback. The direct run exercises recogniser setup, conversion and recognition without the capture controller. Each process ran an initial clip then 42 warm calls, covering 14 repetitions of three short utterances.

| Path | First call ms | Warm median / p95 ms | User / system CPU s | Peak process RSS bytes |
|---|---:|---:|---:|---:|
| Full engine with immediate release | 684.99 | 118.08 / 152.54 | 0.56 / 0.19 | 20,873,216 |
| Direct recognition | 243.10 | 123.57 / 159.53 | 0.54 / 0.15 | 20,840,448 |

Both runs had 0/448 word errors and 126/126 key terms present. For the full engine, median and p95 time from input stop to final callback were 117.95 and 152.39 ms. Start to acceptance of the first preloaded PCM frame was 0.031 and 0.036 ms. That last interval measures only local dispatch and queue overhead. It omits Bluetooth and USB routing, device startup, permission dialogs and the physical microphone. No keystroke or insertion time is included. This is not evidence of a sub-150 ms hardware activation.

An earlier 21-call immediate-release experiment recorded Balanced p95 of 222.71 ms and Accurate p95 of 270.42 ms from stop to final. That spread illustrates run-to-run variation. We retained the original profile defaults, model lifetime and language checks. No change in energy use or finalisation speed has been established.

To reproduce the revised measurements after generating fixtures as below, run the following from the repository root.

```sh
Scripts/swiftc -whole-module-optimization -O Sources/Voice/*.swift Tests/VoiceBenchmark.swift -o .build/VoiceBenchmark
/usr/bin/time -l .build/VoiceBenchmark .build/fixtures Balanced 42 --capture
/usr/bin/time -l .build/VoiceBenchmark .build/fixtures Balanced 42
```

### Capture stability under concurrent work

Build 2 used the identical three synthetic clips for one initial call and 1,000 measured Balanced turns. The timing begins at a synthetic input with preloaded buffers. The actual VoiceEngine captures, converts, stops and drains through on-device recognition. The first full turn took 1,406.37 ms. Measured stop to final was 180.67 ms median and 319.25 ms p95. Full synthetic turns took 180.85 ms median and 319.50 ms p95. All 1,000 finished with 0 errors across 10,668 repeated reference words and 3,000 of 3,000 target terms present.

The run took 202.78 s wall time. The harness used 17.94 s user time, 4.90 s system time and a peak resident set of 20,398,080 bytes. Other builds and tests were running. Framework services are separate processes. This measures stability under load. It cannot estimate microphone wake, the accuracy of new speech, full app memory, power or verified insertion latency. The earlier direct 1,000-call run bypassed the desktop capture lifecycle.

```sh
Scripts/swiftc -O -whole-module-optimization -parse-as-library Sources/Voice/*.swift Tests/VoiceBenchmark.swift -o .build/capture-long
/usr/bin/time -l .build/capture-long .build/fixtures Balanced 1000 --capture
```

## Earlier direct measurement on 12 December 2026

The following results predate the raw PCM queue. Check out revision `8ee231e` in a separate checkout to reproduce the earlier implementation.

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
