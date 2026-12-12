# macOS distribution

**NO-GO.** No valid signing identity was available on the development Mac. No release signing, Apple submission, notarisation, stapling or publication took place. The application’s local ad hoc build is for development. The release path below is for an authorised operator once the acceptance gates are met.

## Offline checks

Start with an Apple Silicon Mac, macOS 26 SDK, Swift 6.2, Git, jq and the macOS command line tools. Use the exact reviewed revision on a clean checkout. Record the commit and tool versions. Review the release inventory, licence and corresponding source against the intended binary.

```sh
Scripts/check-update --self-test
Scripts/distribute 2.0.0 --preflight
```

Preflight builds from a freshly extracted archive of HEAD. This ensures ignored binaries and local edits are excluded. It checks both executable architectures, app signature structure, versions and SPDX header. Scripts/build also needs to work outside a Git checkout. The current development image uses version 2.0.0 and build 2. Any later update needs a larger integer build. The process is repeatable, while signing timestamps, notarisation tickets, compression and disk image metadata can change file hashes.

## Authorised production packaging

Use a dedicated release Mac. Keep signing material outside the repository, workspace outputs and logs.

- Set `JSI_DEVELOPER_ID` to the exact 40-character uppercase identity fingerprint from `security find-identity -v -p codesigning`. The certificate must be a valid Developer ID Application identity with a usable private key.
- Set `JSI_NOTARY_PROFILE` to an existing notarytool Keychain profile. Create credentials interactively using `xcrun notarytool store-credentials` when required.
- Set `JSI_UPDATE_KEY` and `JSI_UPDATE_PUBLIC` to absolute paths to a dedicated update-signing private PEM and its independently trusted public PEM. Use, for example, an encrypted ECDSA P-256 key in an operator-owned file with permissions 0600. OpenSSL prompts when the private key is needed. Distribute the trusted public key or a verified fingerprint through an independent channel before enabling updates. Keep key rotation under separate review.

The following invocation contacts Apple for signing timestamps and submits the app archive and disk image to Apple. It never uploads to GitHub.

```sh
Scripts/distribute 2.0.0 --submit-to-apple
```

The script signs the helper before the app, enables the hardened runtime, waits for acceptance, staples the app and checks it with Gatekeeper. It builds a drag-to-Applications DMG, signs and notarises that image, validates stapling and runs Gatekeeper again. Output moves to `dist/release-2.0.0` only after verification. Record the submission IDs privately. Validate on a different Mac using a quarantined download, including an offline launch, microphone privacy, Accessibility, CLI execution, update, rollback and uninstall. Reconcile the shipped SBOM and licence obligations before approval.

See [Apple’s signing workflow](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac) and [Apple’s notarisation guidance](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

## Signed update verification

Use an already trusted copy of the verifier and an independently provisioned public key. Place the DMG, update.json and update.sig in a private local directory. The third argument is the existing app’s CFBundleVersion, or 0 for a fresh install.

```sh
Scripts/check-update "$DOWNLOAD_DIRECTORY" "$JSI_UPDATE_PUBLIC" 0
```

The verifier authenticates the exact manifest bytes before parsing, validates the repository, schema, version, build and commit format, then checks the matching disk image size and SHA-256. This covers the image only. Check the separate source and SPDX inventory against the trusted release revision. SHA256SUMS detects corruption but cannot authenticate files independently. The verifier never installs files or bypasses Gatekeeper. There is no automatic update service, pin bootstrap or in-app updater.

## Draft GitHub Release

After approval, confirm the exact release tag exists on the intended repository and points at the packaged commit. Recheck the revision, signatures and all hashes before running this separate publishing command. No draft release is created by the packaging script.

```sh
set -eu
cd dist/release-2.0.0
shasum -a 256 -c SHA256SUMS
test "$(git rev-parse 'v2.0.0^{commit}')" = "$(jq -r .commit update.json)"
gh release create v2.0.0 --draft --verify-tag --repo kierantrestain/Justsayit2 \
  --title "Just Say It 2.0.0" --notes-file release-notes.md \
  Just-Say-It-2-2.0.0-arm64.dmg Just-Say-It-2-2.0.0-source.tar.gz \
  sbom.spdx.json LICENSE SHA256SUMS update.json update.sig
```

The generated notes include direct download links for the DMG and matching source archive. Verify public download access and durable source availability at publication. [GitHub CLI release options](https://cli.github.com/manual/gh_release_create) describe draft and tag verification behaviour.

## Local evidence

The offline update self-test used a disposable local key and fixture bytes. It accepted the correct signature, rejected a replayed build, rejected a same-length image change, rejected a changed manifest and rejected a valid signature for a different product. Shell syntax checks passed. Missing identity, unsupported command mode and dirty checkout checks failed closed. The real Developer ID and notarisation path remains untested.
