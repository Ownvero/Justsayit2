import Speech
import SwiftUI

struct ModelsView: View {
    @AppStorage("voice.locale") private var active = "en-GB"
    @AppStorage("voice.profile") private var profile = VoiceProfile.balanced
    @AppStorage("voice.pause") private var pause = 1.4
    @AppStorage("voice.preview") private var preview = true
    @AppStorage("voice.quick") private var quick = false
    @State private var available: [String] = []
    @State private var installed = Set<String>()
    @State private var selected = ""
    @State private var loading = true
    @State private var notice: String?
    @State private var download: Task<Void, Never>?
    @State private var progress: Progress?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Apple Speech").font(.headline)
                        Spacer()
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await refresh() }
                        }
                        .disabled(loading || download != nil)
                    }
                    Text("Dictation and file transcription run on this Mac. Installing a language requires a download from Apple.")
                        .foregroundStyle(.secondary)
                    if loading {
                        ProgressView("Checking installed languages…").controlSize(.small)
                    } else if available.isEmpty {
                        Label("On-device transcription is unavailable on this Mac.", systemImage: "exclamationmark.triangle")
                    } else {
                        language
                    }
                    if let notice {
                        Label(notice, systemImage: "exclamationmark.triangle")
                            .accessibilityLabel("Download issue. " + notice)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recognition profile").font(.headline)
                    Picker("Recognition profile", selection: $profile) {
                        ForEach(VoiceProfile.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                    Text(profile.help).foregroundStyle(.secondary)
                    if profile == .custom {
                        Toggle("Preview unfinished phrases", isOn: $preview)
                        Toggle("Prioritise speed", isOn: $quick)
                        HStack {
                            Slider(value: $pause, in: 0.6...5, step: 0.1) { Text("Pause before stopping") }
                            Text("\(pause, specifier: "%.1f") s")
                                .monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                        }
                    }
                    Text("Pause detection applies to hands-free dictation. All profiles use the same model and take effect on your next recording.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
        }
        .task { await refresh() }
    }

    @ViewBuilder private var language: some View {
        HStack {
            Label(installed.contains(active) ? "Ready offline" : "Language needed",
                  systemImage: installed.contains(active) ? "checkmark.circle" : "arrow.down.circle")
            Spacer()
            Text(name(active)).foregroundStyle(.secondary)
        }
        Picker("Language", selection: $selected) {
            ForEach(available, id: \.self) { code in
                Text(name(code) + (installed.contains(code) ? " · Installed" : "")).tag(code)
            }
        }
        .disabled(download != nil)
        if download != nil {
            if let progress {
                ProgressView(progress).accessibilityLabel("Downloading language")
            } else {
                ProgressView("Preparing download…").controlSize(.small)
            }
            Button("Cancel download", role: .cancel) {
                progress?.cancel()
                download?.cancel()
            }
        } else if !installed.contains(selected) {
            Button("Download and use \(name(selected))") {
                download = Task { await install(selected) }
            }.buttonStyle(.borderedProminent)
        } else if selected != active {
            Button("Use \(name(selected))") { active = selected; notice = nil }
                .buttonStyle(.borderedProminent)
        }
    }

    private func name(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    private func refresh() async {
        loading = true
        let locales = await SpeechTranscriber.supportedLocales
        let local = await SpeechTranscriber.installedLocales
        available = SpeechTranscriber.isAvailable ? locales.map { $0.identifier(.bcp47) }
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } : []
        installed = Set(local.map { $0.identifier(.bcp47) })
        if !available.contains(selected) {
            selected = available.contains(active) ? active : available.first ?? ""
        }
        loading = false
    }

    private func install(_ code: String) async {
        notice = nil
        defer { download = nil; progress = nil }
        do {
            let module = SpeechTranscriber(locale: Locale(identifier: code), preset: .transcription)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                progress = request.progress
                try Task.checkCancellation()
                try await request.downloadAndInstall()
            }
            await refresh()
            try Task.checkCancellation()
            guard installed.contains(code) else { throw VoiceFailure.missingLanguage }
            active = code
        } catch {
            await refresh()
            if !Task.isCancelled {
                notice = "The language couldn’t be installed. Check your connection and free space, then retry."
            }
        }
    }
}
