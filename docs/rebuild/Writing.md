# Writing and optional editing

## Daily use

Choose a default in Modes and try a typed phrase. App overrides match the captured bundle identifier. The built-in list includes Mail, Outlook, Slack, Teams, Word, Notion, ChatGPT, Claude, Xcode and VS Code. The app picker also accepts installed web apps with their own bundle identifier. Browser tabs, including Gmail, share the browser’s mode. The writing engine reads no surrounding text, page URL, title or screen content.

- Intelligent trims selected hesitations and repeated pronouns or articles. It recognises English punctuation, “new line”, “new paragraph”, “bullet point” and “start heading”. A single-word restart such as “Friday scratch that Thursday” can correct a false start. The grammar is deliberately limited. Literal discussions of formatting or “scratch that” can still be misread.
- Messaging leaves casing and final stops as spoken. Casual keeps hesitations. Professional adds sentence casing and a final stop. Email also separates a greeting or sign-off. Developer interprets spoken path punctuation and the prefixes “camel case” and “snake case”.
- Verbatim returns the recogniser output unchanged. “Preserve exact wording in every app” overrides application rules. The speech engine may still normalise what it hears. Non-English locales bypass English formatting. Exact dictionary rules and explicit templates can still apply.
- A template wraps the final passage once at the literal marker `{{text}}`. It cannot run code. In English dictation, “insert snippet signature” expands a saved snippet named “signature” only as a whole utterance. Expansion text bypasses further commands and transformations.
- The dedicated command parser accepts a closed vocabulary for selection replacement, case conversion, deletion, line or character movement, snippets, undo and redo. No free-form commands, external communications or shell execution. The desktop session owns target validation and confirmation.

## Dictionary and data ownership

The SQLite library key `writing.v2` holds one versioned JSON document. Its `mode` field is a lowercase WritingMode raw value. Routes, templates, literal preference, entries, suggestions threshold and snippets share the transaction. Failed writes leave the active configuration unchanged. Unreadable or incompatible documents lock writes and fall back to literal mode.

Add a spelling and pronunciation in Dictionary, approve a proposed alias after a search, or save a correction from Review dictation. The longest whole phrase wins. Exact matches are protected from case changes and further expansion. Dismissed spelling suggestions are excluded per entry and can be restored in Edit. Soundex and a normalised edit distance generate suggestions for ASCII words of 4–64 characters. The threshold controls spelling similarity, not an acoustic confidence score. Remove an approved alias to reverse learning. There is no background keystroke observer. Recognition hints are deduplicated, ordered by imported weight and capped at 100 short terms.

For migration, export the old app’s dictionary to JSON. Choose **Dictionary → Tools → Import CSV or JSON** and review the entries before adding them. Legacy formats include `replacements`, `customWords`, `terms`, `items` and `entries`, with string or array triggers and optional case sensitivity or weight. Each alias becomes a row. Existing phrases win when importing conflicts. No old installation or user data is changed. Use JSON for full fidelity. UTF-8 CSV accepts a two-column `heard,preferred` or `from,to` header and the app’s six-column export with collections, case sensitivity, weight and exclusions. CSV exports quote fields and escape spreadsheet formula prefixes. Files are plaintext. Share only intended terms. Engineering and film vocabulary packs use the same preview and merge path. Sharing is by explicit file exchange only.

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
