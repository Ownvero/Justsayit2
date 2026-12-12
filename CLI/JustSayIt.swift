import Foundation

@main struct JustSayItCLI {
    private static let usage = """
    Usage: jsi format < input.txt
    Format up to 16384 bytes of UTF-8 text using the running Just Say It app.
    First enable local formatting in Settings. Only standard output receives the result.
    """

    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--help"] || arguments == ["-h"] {
            print(usage)
            return
        }
        guard arguments == ["format"] else { fail(usage) }
        do {
            let limit = FormatChannel.requestLimit
            var input = Data()
            while let bytes = try FileHandle.standardInput.read(upToCount: limit + 1 - input.count),
                  !bytes.isEmpty {
                input.append(bytes)
                guard input.count <= limit else { throw ChannelError.invalid }
            }
            guard let text = String(data: input, encoding: .utf8), !input.contains(0),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ChannelError.invalid }
            let result = try await FormatChannel.format(text, key: FormatCredentials.read())
            try FileHandle.standardOutput.write(contentsOf: Data(result.utf8))
        } catch ChannelError.invalid {
            fail("Expected 1 to 16384 bytes of non-empty UTF-8 text without null bytes.")
        } catch ChannelError.credential {
            fail("Enable local formatting in Just Say It and allow access to the keychain item.")
        } catch {
            fail("Formatting failed. Check local formatting is enabled and try again.")
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
