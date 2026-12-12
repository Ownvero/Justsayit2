import SwiftUI

struct ProviderSettings: View {
    @AppStorage("provider.kind") private var kind = Provider.Kind.off.rawValue
    @AppStorage("provider.ollamaModel") private var local = ""
    @AppStorage("provider.anthropicModel") private var hosted = ""
    @AppStorage("provider.hasKey") private var saved = false
    @AppStorage("provider.instruction") private var editInstruction = Provider.initialInstruction
    @State private var key = ""
    @State private var message = ""
    @State private var deleting = false

    var body: some View {
        Picker("Optional editing provider", selection: $kind) {
            Text("Off").tag("off")
            Text("Ollama on this Mac").tag("ollama")
            Text("Anthropic with your key").tag("anthropic")
        }
        .onChange(of: kind) { _, _ in key = ""; message = "" }
        .onDisappear { key = "" }
        if kind == "ollama" {
            TextField("Installed model and tag", text: $local, prompt: Text("name:tag"))
            Text("Use a downloaded model on 127.0.0.1:11434. Only use a server you trust. Disable cloud features in Ollama for offline use.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if kind == "anthropic" {
            TextField("Anthropic model ID", text: $hosted)
            HStack {
                SecureField(saved ? "Replacement key" : "API key", text: $key)
                Button("Save to Keychain") {
                    do {
                        try ProviderKey.save(key)
                        saved = true
                        key = ""
                        message = "Key saved to this Mac"
                    } catch { message = error.localizedDescription }
                }.disabled(!ProviderKey.valid(key))
            }
            Text("Approved edits send the passage and instruction to api.anthropic.com. Your account may incur charges.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if saved {
            LabeledContent("Anthropic key on this Mac") {
                Button("Remove key…", role: .destructive) { deleting = true }
                    .confirmationDialog("Remove the saved Anthropic key?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) {
                            do {
                                try ProviderKey.remove()
                                saved = false
                                key = ""
                                message = "Key removed"
                            } catch { message = error.localizedDescription }
                        }
                    }
            }
        }
        if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        if kind == "ollama" || kind == "anthropic" {
            TextField("Default editing instruction", text: $editInstruction, axis: .vertical).lineLimit(1...4)
            if Provider.destination == nil {
                Text(kind == "ollama" ? "Enter the exact local model ID." : "Provide a valid model ID and save your API key.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Each request needs approval. Dictation never uses an editing provider automatically.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
