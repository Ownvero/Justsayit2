import Foundation
import AVFoundation
import Speech

// Detach the two production files under benchmark from the app's settings,
// private alignment data types and debug logging. No storage or log output.
struct PronunciationEnrollmentCapture {}
struct DictionaryLearningAlignment {}
struct SettingsStore {
    static let shared = Self()
    let selectedAppleSpeechLocale = Locale(identifier: "en-GB")
}
struct DebugLogger {
    static let shared = Self()
    func debug(_ text: String, source: String) {}
    func info(_ text: String, source: String) {}
    func warning(_ text: String, source: String) {}
}

@main struct BaselineRunner {
    static func main() async throws {
        let corpus = try ["britain","america","noisy"].map { name in
            let f = try AVAudioFile(forReading: URL(fileURLWithPath: name + ".wav"))
            precondition(f.processingFormat.channelCount == 1 && f.processingFormat.sampleRate == 16000)
            let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: UInt32(f.length))!
            try f.read(into: buf)
            return Array(UnsafeBufferPointer(start:buf.floatChannelData![0], count:Int(buf.frameLength)))
        }
        let installed = await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == "en-GB" }
        guard installed else { print("Install English (UK) first"); exit(2) }
        let start = DispatchTime.now().uptimeNanoseconds
        let provider = AppleSpeechAnalyzerProvider()
        try await provider.prepare(progressHandler: nil)
        print("prepare",Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        for i in 0...21 {
            let id = max(0,i-1) % corpus.count
            let t = DispatchTime.now().uptimeNanoseconds
            let result = try await provider.transcribeFinal(corpus[id])
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6
            let text = result.text.lowercased().split(whereSeparator:{ !$0.isLetter }).map { String($0) }
            let expected = ["please ask fiona to send the blue folder to bristol on friday",
                            "do not cancel the meeting with martin in boston tomorrow",
                            "olivia will bring the annual report to london on monday"][id].split(separator: " ").map { String($0) }
            let entities = [["fiona","bristol","friday"],["not","martin","boston"],["olivia","london","monday"]][id]
            var row = Array(0...text.count)
            for (i, w) in expected.enumerated() {
                var next = [i+1]
                for (j,v) in text.enumerated() {
                    next.append(min(next[j] + 1, row[j+1] + 1, row[j] + (w == v ? 0 : 1)))
                }
                row = next
            }
            print(i, id, elapsed, row.last!, expected.count, entities.filter(text.contains).count)
        }
    }
}
