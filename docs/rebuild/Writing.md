# Writing and optional editing

## Daily use

Choose a default in Modes and try a typed phrase. App overrides match the captured bundle identifier. The built-in list includes Mail, Outlook, Slack, Teams, Word, Notion, ChatGPT, Claude, Xcode and VS Code. The app picker also accepts installed web apps with their own bundle identifier. Browser tabs, including Gmail, share the browser’s mode. The writing engine reads no surrounding text, page URL, title or screen content. The delivery layer has a separate opt-in spacing control. It requests at most one UTF-16 code unit on each side of an empty selection, retains only spacing decisions and skips Verbatim, developer mode and recognised commands. Only an explicit Retake checks the exact range of the preceding insertion.

- Intelligent trims selected hesitations and repeated pronouns or articles. It recognises English punctuation, “new line”, “new paragraph”, “bullet point” and “start heading”. Start a line with “numbered list” and separate entries with “next item”. A new line ends the list. The formatter handles a narrow range of same-category restarts such as “Friday scratch that Thursday”, “Friday, sorry, Thursday”, “Sam, I mean Alex” or “£15, sorry, £50”. It leaves a change of currency or an isolated apology for review. These English rules depend on the recogniser’s punctuation and casing. They can misinterpret quoted instructions, names and deliberate repetition. Use Verbatim for literal discussions of these phrases.
- Messaging leaves casing and final stops as spoken. Casual keeps hesitations. Professional adds sentence casing and a final stop. Email also separates a greeting or sign-off. Developer interprets spoken path punctuation and the prefixes “camel case” and “snake case”.
- Verbatim returns the recogniser output unchanged. “Preserve exact wording in every app” overrides application rules. The speech engine may still normalise what it hears. Non-English locales bypass English formatting. Exact dictionary rules and explicit templates can still apply.
- A template wraps the final passage once at the literal marker `{{text}}`. It cannot run code. In English dictation, “insert snippet signature” expands a saved snippet named “signature” only as a whole utterance. Expansion text bypasses further commands and transformations.
- The dedicated command parser accepts a closed vocabulary for selection replacement, case conversion, deletion, line or character movement, snippets, undo and redo. No free-form commands, external communications or shell execution. The desktop session owns target validation and confirmation.

## Dictionary and data ownership

The SQLite library key `writing.v2` holds one versioned JSON document. Its `mode` field is a lowercase WritingMode raw value. Routes, templates, literal preference, entries, suggestions threshold and snippets share the transaction. Failed writes leave the active configuration unchanged. Unreadable or incompatible documents lock writes and fall back to literal mode.

Add a spelling and pronunciation in Dictionary, approve a proposed alias after a search, or save a correction from Review dictation. The longest whole phrase wins. Before expanding aliases, the formatter shields common web and email addresses, file paths, dotted identifiers, mixed-case technical terms, handles and backtick spans. This is a lexical check, so quoted prose and unusual address syntax still require review. Exact matches are protected from case changes and further expansion. Dismissed spelling suggestions are excluded per entry and can be restored in Edit. Soundex and a normalised edit distance generate suggestions for ASCII words of 4–64 characters. The threshold controls spelling similarity, not an acoustic confidence score. Remove an approved alias to reverse learning. There is no background keystroke observer. Recognition hints are deduplicated, ordered by imported weight and capped at 100 short terms.

For migration, export the old app’s dictionary to JSON. Choose **Dictionary → Tools → Import CSV or JSON** and review the entries before adding them. Legacy formats include `replacements`, `customWords`, `terms`, `items` and `entries`, with string or array triggers and optional case sensitivity or weight. Each alias becomes a row. Existing phrases win when importing conflicts. No old installation or user data is changed. Use JSON for full fidelity. UTF-8 CSV accepts a two-column `heard,preferred` or `from,to` header and the app’s six-column export with collections, case sensitivity, weight and exclusions. CSV exports quote fields and escape spreadsheet formula prefixes. Files are plaintext. Share only intended terms. Engineering and film vocabulary packs use the same preview and merge path. Sharing is by explicit file exchange only.

### Suggestions from edits

An edit can propose a spelling correction. The comparison examines at most 16 KiB per draft. It accepts a single changed span with identical surrounding text, such as “Smyth” to “Smith” or “type script” to “TypeScript”. Each side is limited to three words and 48 characters. One side must be a single word. Multiword changes must agree after joining, folding case and removing diacritics. For single words the first folded letter must match and normalised edit similarity must reach 70%. The filter excludes digits, embedded punctuation, repeated source phrases, existing rules, and a limited English list of negations, dates, numbers and commitment words.

Check both spellings before choosing **Add to dictionary**. The rule applies across apps unless overridden by verbatim settings. The comparison alone saves nothing. Undo the addition immediately or remove the rule from the Approved corrections collection later. The filter cannot distinguish all changes of meaning or identify secrets. No live typing outside the review field is observed.

## Optional provider boundary

The default is off. Dictation never invokes this network path. In Settings choose a model and configure the instruction. Review dictation asks before sending the edited passage and instruction. The provider and model must still match the confirmation. Reject redirects and incomplete output. Keep the original available, compare the response and choose whether to save. No tools or actions are exposed to the model. Factual accuracy and preservation of meaning still require user review.

- [Ollama chat](https://docs.ollama.com/api/chat) is fixed to HTTP loopback on 127.0.0.1 port 11434. Enter an exact installed name and tag. A [model inventory](https://docs.ollama.com/api/tags) check precedes each text request. Reject cloud-labelled names and remote metadata. Only use a trusted server. Loopback alone cannot verify how another process handles inputs. [Disable Ollama cloud features](https://docs.ollama.com/faq) for offline use.
- [Anthropic Messages](https://platform.claude.com/docs/en/api/messages/create) uses HTTPS at api.anthropic.com, [API version](https://platform.claude.com/docs/en/api/versioning) 2023-06-01 and a user-supplied model ID. The API key uses a non-synchronising Keychain item. Disabling the provider leaves the key available until explicitly removed. Hosted processing is subject to the user’s provider account, terms and charges.
- Requests use an ephemeral URLSession without cookie, credential or response caches, a 60-second total timeout and a 1 MiB response ceiling. Model IDs and default instructions are local preferences. Keep secrets out of instructions. The adapter writes no requests, drafts, responses or API keys to logs.

## Verification

Run from the repository root with macOS 26 or later.

```sh
mkdir -p .build
Scripts/swiftc -parse-as-library Sources/Library/LocalStore.swift Sources/Writing/*.swift Tests/Writing.swift -o .build/writechecks
.build/writechecks
Scripts/swiftc -parse-as-library Sources/Intelligence/Provider*.swift Tests/ProviderChecks.swift -o .build/provider-checks
.build/provider-checks
```

Both suites passed locally. Test-first cycles covered formatting, command routing, exact aliases, snippets, templates, locale isolation, CSV quoting, legacy migrations, duplicate import, SQLite reopen, corrupt-document protection, phonetic suggestion dismissal and provider request/response validation. Regression tests reproduced and fixed accidental changes to “I don't scratch that surface”, case-sensitive aliases at sentence starts, and names containing the word “comma”.

A separate disposable loopback HTTP fixture verified changed consent made no request, a remotely tagged model received no passage, a 307 redirect was rejected, and a complete synthetic local response reached the caller. This was transport testing only. No live hosted provider, actual Ollama inference, Keychain prompt behaviour, full dictionary load performance or browser-specific delivery was verified by these checks.

For Astryx’s settings-sidebar pattern the mode picker and app rows stay in one pane. Dictionary and Snippets reuse the same search, collection and edit controls. An Unslop review of native NSHostingView captures found the empty-state toolbar was vertically centred and the message drifted left. A second render at 690 × 550 confirmed top-aligned search and centred empty states in light and dark appearances.

### Formatting challenge, 12 December 2026

The previous rebuild revision was compiled in isolation from Git alongside the current formatter on the same Apple M2. Each case uses an authored, synthetic transcript, a specified writing mode, a locale flag and a fixed sample dictionary. A pass requires the entire string to match, including case, spacing, punctuation and line breaks.

| Group | 8ee231e | Revised |
|---|---:|---:|
| Names, links, paths, identifiers and literal spans | 5/14 | 14/14 |
| Meaning, negation, dates and repetition | 12/22 | 22/22 |
| Explicit self-corrections | 5/10 | 10/10 |
| Punctuation, headings, lists and email | 8/16 | 16/16 |
| Other languages and writing modes | 11/13 | 13/13 |
| **Total** | **41/75** | **75/75** |

These are regression cases developed alongside the rules. The initial pass exposed corruption of links and identifiers. The next cases caught lost negation context, number fragments and doubled punctuation. The suggestion tests first failed because the comparison was missing, then exposed a proposed rule for a protected identifier. The tests exercise spelling proposals, explicit approval, reversal, repeated phrases, changed quantities, multiple edits and address exclusions. These examples measure deterministic text conversion only. They cannot establish recognition accuracy or performance on unseen dictation.

The separate timing pass used a fixed 26-word input with 0, 100 or 5,000 synthetic aliases sharing a prefix. It excluded alias creation, skipped one warm-up, and timed 31 consecutive format calls per configuration. Median and nearest-rank p95 wall time in milliseconds follow.

| Entries | 8ee231e median / p95 | Revised median / p95 |
|---|---:|---:|
| 0 | 0.104 / 0.136 | 0.381 / 0.444 |
| 100 | 0.380 / 0.453 | 0.359 / 0.369 |
| 5,000 | 10.947 / 15.422 | 0.307 / 0.339 |

The additional checks cost 0.277 ms at the median with an empty dictionary. At 5,000 entries the measured median fell by a factor of about 36. The desktop app builds the lookup table and recognition hints when loading or changing a dictionary. Copies reuse the same index until mutated. These figures exclude loading, saving and initial index construction. The synthetic distribution stresses a shared prefix and is particularly favourable to indexed lookup. This is one warm, synthetic run. Hardware load, alias distribution and longer text can change the timings.

Run from the repository root. The report flag allows the reference run to finish despite expected mismatches. Omitting it makes any mismatch fail the command.

```sh
set -eu
mkdir -p .build/writing-baseline
git show 8ee231e135b82caccb4395b8c27436db69e1f964:Sources/Writing/Rules.swift > .build/writing-baseline/Rules.swift
for source in .build/writing-baseline/Rules.swift Sources/Writing/Rules.swift; do
  Scripts/swiftc -O -whole-module-optimization -parse-as-library "$source" \
    Tests/WritingChallenge.swift -o .build/writing-baseline/challenge
  .build/writing-baseline/challenge --timing --report
done
.build/writing-baseline/challenge
```
