# Local formatting API and CLI

In Settings, turn on **Allow local formatting until quit**. The switch starts a listener for the current launch and rotates the app’s local formatting credential in the login keychain. Leave it off unless another process needs access. Disabling it closes all current connections. The old credential remains in Keychain until replaced on the next enable. Enabling and using the CLI may prompt for Keychain access. Approve only a trusted build. A caller with access to this key can exercise your personal writing rules, including any snippet expansions.

For a bundle located at `$APP`, use the helper directly.

```sh
printf '%s' 'this is a test' | "$APP/Contents/Helpers/jsi" format
```

The CLI accepts 1–16,384 bytes of non-blank UTF-8 without a null byte on standard input. It writes the formatted result to standard output and exits zero on success. Diagnostics go to standard error. Avoid placing sensitive input in command arguments or shell history. The app invokes its local formatter without an application target. This interface does not accept recording, history, keyboard, selection, remote rewrite or insertion commands.

## Wire format, version 1

- One request per TCP connection to IPv4 loopback on port 49714. The app uses [Network.framework’s local endpoint restriction](https://developer.apple.com/documentation/network/nwparameters/requiredlocalendpoint), requires a loopback interface and checks the peer address. Maximum four concurrent connections, 30 accepted attempts per rolling minute including invalid requests and a five-second connection timeout.
- On connection the server sends 32 fresh random challenge bytes. The client and server share a 32-byte generic password in the login [Keychain](https://developer.apple.com/documentation/security/keychain-services) under service `Just Say It 2 · Local formatting`, account `format-v1`. This item has synchronisation disabled. The secret is never sent on the socket.
- Both directions use [AES-256-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm) with a fresh random 12-byte nonce. Each frame consists of a four-byte unsigned big-endian payload size, then nonce, UTF-8 ciphertext and a 16-byte authentication tag. The size includes the nonce and tag. The authenticated additional data is the ASCII literal `jsi/1/format` for requests or `jsi/1/reply` for replies, followed immediately by the challenge bytes. Response text is limited to 65,536 bytes. Invalid frames close the connection.
- The versioned Swift client is in `Sources/Automation/Channel.swift`. Authentication protects the payload and direction. Loopback clients can still consume the connection budget or deny service by occupying the port.

## Verification

```sh
mkdir -p .build
Scripts/swiftc -O Sources/Automation/*.swift Tests/Automation.swift -o .build/automation
.build/automation
Scripts/swiftc -O Sources/Automation/Channel.swift CLI/*.swift -o .build/jsi
.build/jsi --help
```

The native test exchanged encrypted requests over a real ephemeral loopback socket with an in-memory test key and a deterministic uppercase formatter. It verified a maximum-sized Unicode request, rejected an incorrect key without invoking the formatter, checked tampering, changed challenge, direction, oversize input, blank input, rate window and disabled state. CLI help and invalid input exits were verified separately. The test deliberately avoids changing the user’s Keychain. Signed application and helper access, cross-process permission prompts, encrypted traffic observation, hostile-client stress and third-party protocol review are outstanding.
