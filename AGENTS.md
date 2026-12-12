# Just Say It 2

Work on the isolated rebuild branch. Keep production intact. Never import upstream product code or read private recordings to build fixtures. Use synthetic inputs. No transcripts, credentials, system paths or personal data in logs or screenshots.

1. Apply [Matt Pocock engineering skills](https://github.com/mattpocock/skills/tree/26fa27ad68141638ee4bc87a99b37dbca79a13da/skills/engineering). Start each vertical slice at a public seam below. Record a failing behaviour before implementing. Run the focused check, reproduce regressions, review and refactor, then verify the integrated app.
2. Use [Meta Astryx](https://github.com/meta/astryx), @astryxdesign/core 0.7.17, settings-sidebar and AppShell. Translate its navigation, editable rows, labelled fields and actionable empty states into native SwiftUI. No web runtime.
3. Apply [Unslop](https://github.com/heydamir/unslop/tree/896748a3220f50b16070b065941d9abba9e9b4f3) by Damir Sokolovsky (CC BY 4.0). Review real native captures for spacing, colour, icons, copy, type, layout, details, imagery and motion. Fix findings and recheck.
4. Use [REA](https://github.com/morluto/rea/tree/a1121b34b9c151351926d53649fb1f341148004f) outside the product. Use repository tools on source, inspect-desktop-application on shipped bundles. Record observed evidence, limitations and decisions in docs/rebuild.
5. Run offline by default. Fail closed on destination, security, permission or language uncertainty. Never send keystrokes to submit. Require explicit recording consent for meetings. Keep capture and optional retention separate. No pretended integrations, test data in product, auto-publish or production-readiness claims.

## Public seams from the acceptance brief

- Audio to transcript checks consent, levels, partial/final recognition and cancellation. Real devices require separate tests.
- Transcript to text checks preservation, substitutions, migration, modes and safe command grammar. It cannot establish acoustic accuracy.
- Destination to insertion checks identity, selection, blocked fields and at most one attempt. Verify actual editor support separately.
- Library to reopened records checks transactions, recovery, search, purge and encrypted portability. It cannot guarantee physical flash erasure.
- Recording to meeting checks timed edits, resumption and export. Hardware capture and speaker accuracy need real sessions.

Keep commands, limitations, evidence and a GO or NO-GO decision in docs/rebuild. Research tools stay outside the release.
