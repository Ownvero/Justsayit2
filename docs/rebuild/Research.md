# Speech and workflow investigation

Checked 12 December 2026. These observations inform design and tests. They do not establish feature parity, benchmark results or clearance for distribution.

## Repository evidence

Following [REA’s routing guidance](https://github.com/morluto/rea/blob/a1121b34b9c151351926d53649fb1f341148004f/.agents/skills/reverse-engineer-anything/SKILL.md), use GitHub source for implementation questions and static artifact inspection for shipped weights. Each requested repository resolved, with two redirects shown below. GitHub reported all ten as unarchived. Dates are default-branch tip committer dates in UTC, a recency signal only. Links pin the exact source and root licence examined.

| Project and implementation | Commit date | Root licence | Observation and consequence |
|---|---|---|---|
| [FluidVoice](https://github.com/altic-dev/FluidVoice/blob/c5470d03b2b427007871bccb400a3e06a4a9ccd0/Sources/Fluid/Services/DeliveryTargetAssessment.swift) | 2026-12-10 | [GPLv3](https://github.com/altic-dev/FluidVoice/blob/c5470d03b2b427007871bccb400a3e06a4a9ccd0/LICENSE) | macOS AX role classification has an unknown state. A permissive fallback can reach unsupported fields. Reject ambiguous or secure destinations, retain recoverable text and recheck selection. |
| [Handy](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/paste_tx/macos.rs) | 2026-12-09 | [MIT](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/LICENSE) | The Rust/AppKit bridge serves promised pasteboard data and compares change counts. A receipt can be a clipboard manager. Prefer direct selection mutation and never infer successful insertion from a clipboard read alone. |
| [VoiceInk](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Features/Dictionary/Workflows/PhoneticVocabularyMatcher.swift) | 2026-12-08 | [GPLv3¹](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/LICENSE) | The matcher prepares spelling and sound indexes with a language-specific filter. Preserve exact aliases in every language. Restrict approximate matches to suggestions with user review. |
| [FluidAudio](https://github.com/altic-dev/FluidAudio/blob/67146142b7bdd011b456125eb571fd7b567a038b/Sources/FluidAudio/ASR/Parakeet/Streaming/Nemotron/NemotronStreamingAsrManager.swift) | 2026-12-02 | [Apache-2.0](https://github.com/altic-dev/FluidAudio/blob/67146142b7bdd011b456125eb571fd7b567a038b/LICENSE) | The Core ML manager tracks mel frames and encoder states. Reset state at every session and benchmark warm and cold paths independently. Review each model separately. |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/c331e9ca30b539cb5104150cabd654b6d6cd011c/examples/stream/stream.cpp) | 2026-12-11 | [MIT](https://github.com/ggml-org/whisper.cpp/blob/c331e9ca30b539cb5104150cabd654b6d6cd011c/LICENSE) | The C++ example has stepped overlapping windows, a VAD path and a GPU switch. Explicitly measure repeated words at window boundaries and avoid duplicate commits. |
| [faster-whisper](https://github.com/SYSTRAN/faster-whisper/blob/6cb639e70786aea42b9233006ae60eaf07190bdb/faster_whisper/transcribe.py) | 2026-11-12 | [MIT](https://github.com/SYSTRAN/faster-whisper/blob/6cb639e70786aea42b9233006ae60eaf07190bdb/LICENSE) | The Python/CTranslate2 batch pipeline maps timestamps back after VAD. Keep offsets on the original media clock. Avoid a Python installation in a native desktop build. |
| [Silero VAD](https://github.com/snakers4/silero-vad/blob/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/src/silero_vad/utils_vad.py) | 2026-11-26 | [MIT](https://github.com/snakers4/silero-vad/blob/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/LICENSE) | At 16 kHz the implementation processes 512 samples per frame and uses distinct low and high thresholds. Evaluate delayed endpointing against quiet consonants and noise. |
| [NeMo → NVIDIA-NeMo/Speech](https://github.com/NVIDIA-NeMo/Speech/blob/7a9b3ffd953fd47e2ed011c036776a2ea9556407/examples/asr/asr_cache_aware_streaming/speech_to_text_cache_aware_streaming_infer.py) | 2026-12-11 | [Apache-2.0](https://github.com/NVIDIA-NeMo/Speech/blob/7a9b3ffd953fd47e2ed011c036776a2ea9556407/LICENSE) | The streaming evaluation uses cache-aware Conformer inference with an offline comparison. Do not infer streaming accuracy from offline results on the same model. |
| [MLX Swift](https://github.com/ml-explore/mlx-swift/blob/5062160f61fc7e5d9e0612ad507f3b412085200b/Source/MLX/Stream.swift) | 2026-12-12 | [MIT](https://github.com/ml-explore/mlx-swift/blob/5062160f61fc7e5d9e0612ad507f3b412085200b/LICENSE) | Swift stream selection distinguishes CPU and GPU execution. An extra array framework needs a measured workload benefit before adoption. |
| [WhisperKit → argmax-oss-swift](https://github.com/argmaxinc/argmax-oss-swift/blob/10a0d01ba42b20c9438864a46a6b2fcb9c921bf7/Sources/WhisperKit/Core/Audio/EnergyVAD.swift) | 2026-12-12 | [MIT](https://github.com/argmaxinc/argmax-oss-swift/blob/10a0d01ba42b20c9438864a46a6b2fcb9c921bf7/LICENSE) | EnergyVAD supports overlap and rounds up partial frames. Test short trailing speech and avoid truncation when closing a recording. |

¹ GitHub reported NOASSERTION. The [VoiceInk readme](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/README.md#license) identifies GPLv3 and its partial licence points to the complete GNU text. No competitor source or artefact is imported here.

## REA model comparison

Do two nominally similar VAD files have interchangeable packaging? REA 7.0.0 inspected the exact public files below with `rea inspect-model-artifact "$file" --hash full --json`. Independent `shasum -a 256` agreed. Both declare 15 F32 tensors with 309,633 parameters. REA parsed declarations without loading weights into a runtime.

| File | Bytes | Full SHA-256 |
|---|---:|---|
| [Handy Silero v6.2 GGUF](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/resources/models/silero-vad-v6.2-F32.gguf) | 1,241,056 | `0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6` |
| [Silero 16 kHz safetensors](https://github.com/snakers4/silero-vad/blob/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/src/silero_vad/data/silero_vad_16k.safetensors) | 1,239,740 | `64cf7fecff23d5f1c4053940a94290b21959efae78b32b6e535f69758591797d` |

Matching parameter counts do not establish numerical equivalence or compatible loaders. Bind any downloaded asset to a specific format, revision, expected length and digest. Neither inspected file belongs in the build.

## Model selection and distribution review

- [Apple Speech](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition) requires per-locale device support to honour the on-device request flag. Gate both and report unavailability. Keep OS assets under OS management.
- [Whisper](https://github.com/openai/whisper/blob/main/LICENSE) and [GGML conversions](https://huggingface.co/ggerganov/whisper.cpp) indicate MIT terms. Retain notices if bundling. The converted catalogue includes small quantised options. Check SHA-256 independently of the short hashes in the overview.
- [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) lists CC BY 4.0. Track attribution, licence link and transformations including conversion. [Nemotron Speech Streaming EN 0.6B](https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b) lists the NVIDIA Open Model License. Review the exact distribution terms and notices before bundling any derivative. These are different model families, with no blanket approval from the toolkit licence.
- Measure WER, critical entities, first partial, final latency, CPU, memory and energy on matched audio per locale. Include negative controls for silence, noisy speech and repetitions. No comparative winner follows from code inspection.

## Product workflow evidence

These are publicly described behaviours. No access to proprietary implementations, user material or commercial service accounts was needed.

| Product source | Documented behaviour | Design implication |
|---|---|---|
| [Wispr Flow](https://docs.wisprflow.ai/articles/9639977157-view-shared-dictionary-words-and-snippets-in-the-admin-portal) | Personal triggers override matching team entries. | Separate snippets from vocabulary and protect personal rules during imports. |
| [Superwhisper](https://superwhisper.com/changelog) | Per-mode shortcuts, selected-text context and clipboard recovery appear in release notes. | Make mode selection visible and require opt-in for context. Test interrupted delivery. |
| [Aqua Voice](https://aquavoice.com/guide/troubleshooting) | Guidance distinguishes terminology, substitutions and formatting instructions. | Offer exact aliases and a low-risk plain text test before troubleshooting individual apps. |
| [Dragon](https://www.nuance.com/products/help/dragon161/dragon-for-pc/enx/dlg-cp/Content/Correction/correcting_misrecognized_commands.htm) | A modifier disambiguates commands from dictated text. | Use an explicit command mode with exact intent parsing. Never infer actions from ordinary prose. |
| [MacWhisper](https://www.macwhisper.com/) | Batch import, speaker labels and subtitle export. | Use editable time segments shared by playback and exports. |
| [Granola](https://www.granola.ai/blog/query-meeting-notes-across-folders) | Citations point to the transcript segment supporting an answer. | Retain exact evidence and timestamps for decisions and actions. |

