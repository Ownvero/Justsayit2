# Just Say It 2 · Build 2

12 December 2026 · Apple Silicon · **Development review only**

The most important interaction comes just after a mistake. A person who says the wrong day should be able to say the sentence again, see the difference and know which words will change. A person who corrects the spelling of a name should get to decide whether it changes future dictations. The same principle applies to a meeting decision. A reader should be able to check what led to it.

## Daily use

1. Hold **⌃⌥Space** in a supported field. The microphone can begin collecting audio while the on-device model prepares. Releasing after capture starts drains the captured audio. Releasing before the device opens cancels the request.
2. Leave the cursor at the end of the insertion. Tap **⌃⌥F** within two minutes, speak the new wording and tap it again. Read the original and proposed text in the floating panel. **⌃⌥Return** confirms, **Esc** cancels and the review closes after 30 seconds. Alternate modifier pairs follow Settings.
3. Choose **Edit and refine…** on Home for a side-by-side review. An eligible manual correction offers a reversible dictionary rule. An approved rule is saved separately from the transcript. Recognition hints and spelling lookup are prepared when the dictionary changes.
4. Drop a local audio file of up to five minutes on Home. The waveform comes from its samples. The app keeps the latest transcript in memory and saves text only when history is enabled. It makes no stored audio copy. The source file belongs to the user.
5. Use **⌘K** to find a command, snippet, dictionary term, saved dictation or meeting. Empty search shows commands and hides personal text. Search uses the existing local stores. Choosing a copy action puts the selected text on the system clipboard.
6. Turn a transcript line into a decision or action with a time link. Correct a speaker label once for a meeting. Add ownership, due text and completion status. Check the linked passage or listen to that excerpt when audio was retained. [Meeting controls and export](Meetings.md)

[Home](screens/Home.png) · [Dark appearance](screens/Home-dark.png) · [Local voice note](screens/VoiceNote.png) · [Search](screens/Search.png)

## Design references and choices

[Wispr Flow describes spoken corrections, formatting and personal vocabulary](https://wisprflow.ai/features). We used common dictation errors to build exact conversion cases, including corrections that must preserve a negative or a commitment. Learning requires an explicit action.

[Aqua Voice describes contextual editing and replacements](https://aquavoice.com/guide). We limited cursor context to an opt-in spacing check in supported fields. The delivery code requests at most one UTF-16 code unit per side and immediately discards the characters. Verbatim and developer modes bypass spacing. No screen image or page content is used. Showing partial words outside the app also requires opt-in.

[Superwhisper’s changelog](https://superwhisper.com/changelog) highlights the importance of first-word capture, device changes and meeting workflows. Our tests delay recogniser setup, release early, change a field and revisit a saved decision. A hardware test still has to establish when the microphone becomes usable.

These references informed the scenarios. We did not run a head-to-head product benchmark or establish overall market leadership.

## Evidence

| Scenario | Result | Boundary |
|---|---|---|
| [Formatting against build 1](Writing.md) | 41/75 → 75/75 exact cases. At 5,000 similar aliases median time went from 10.947 to 0.307 ms. At zero entries it went from 0.104 to 0.381 ms. | Authored conversions, warm caches, same M2. Excludes index construction and speech. |
| [Early release and stability](Voice.md) | 1,000 completed capture cycles. 180.67 ms median and 319.25 ms p95 from stop to final. | Preloaded synthetic audio, repeated three clips, concurrent build work. |
| Direct insertion and Retake | A real on-device transcript entered a separate native editor. A second transcript stayed in preview until confirmed. Confirming twice made one change. Invalidation during the next recording preserved the editor. | Controlled AppKit editor. Live microphones, other applications and changing window layouts remain open. |
| Search and voice notes | An isolated app typed a query in the search field and used Return to open Dictionary. Audio import produced the expected words, duration and waveform. | The sample used synthetic English audio. Other languages and larger libraries require broader testing. |
| Packaged UI | A clean extraction of the development ZIP passed checksum, signature structure, Home, Search open and close, and Dictionary navigation checks. | Ad hoc signature on the build Mac. No Developer ID or notarisation. |

The first integrated Retake test exposed a fallback to ordinary insertion when the previous result became unavailable mid-speech. The controller now treats every Retake as a replacement request. If its record disappears during speech the new text stays on Home. A successful edit requires the same process, window, element, empty cursor position and exact prior UTF-16 text. The operation can only be used once. Timed expiry, unsupported range reads or an edited field prevent replacement. Accessibility checks and the write are separate OS calls, so a race with another process remains possible. Confirm the field after any uncertain result.

The new native captures caught a low-contrast mode picker in light appearance and a missing search background. The revised picker has a visible indicator and contrasting label. The search layout fits six actions before scrolling. The native and keyboard suites passed after review. REA 7.0.0 examined 12 entries in the optimised local bundle, inferred a native application and reported zero omissions. It probed two files and read 152 bytes. This inventory alone cannot establish runtime behaviour or network isolation.

## Reproduce

Run on an isolated graphical test account with the app closed, an installed en-GB model and Accessibility access for the test runner. The fixtures use Daniel and Samantha. The test runner briefly activates a synthetic editor.

```sh
Scripts/test --native
JSI_SYNTHETIC="$PWD/.build/fixtures/britain.wav" Scripts/snapshots
Scripts/build
Scripts/test-package
Scripts/distribute 2.0.0 --preflight
Scripts/dev-image
```

The [verification register](Verification.md) lists the outstanding release gates. Keep the original app available and this work in draft.
