import AppKit
import CoreText

enum MeetingFormat: String, CaseIterable {
    case txt, md, csv, json, srt, vtt, pdf
}

extension MeetingNote {
    // Only user-reviewed notes leave this view. Keep quotes in the separate transcript.
    var notesText: String {
        guard !items.isEmpty else { return "" }
        func flat(_ value: String) -> String { value.components(separatedBy: .newlines).joined(separator: " ") }
        var result = [flat(title)]
        if interrupted || !pending.isEmpty { result.append("Incomplete recording or transcription") }
        let sources = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for kind in [MeetingItem.Kind.decision, .action] {
            let group = items.filter { $0.kind == kind }
            guard !group.isEmpty else { continue }
            result += ["", kind == .action ? "Actions" : "Decisions"]
            for item in group {
                let prefix = kind == .decision ? "• " : (item.done ? "[x] " : "[ ] ")
                var parts = [prefix + flat(item.text)]
                if !item.owner.isEmpty { parts.append("Owner " + flat(item.owner)) }
                if !item.due.isEmpty { parts.append("Due " + flat(item.due)) }
                if let line = sources[item.sourceID] {
                    parts.append("\(flat(line.speaker)) [\(Self.stamp(line.start))]")
                } else { parts.append("Source unavailable") }
                result.append(parts.joined(separator: " · "))
            }
        }
        return result.joined(separator: "\n")
    }

    static func stamp(_ seconds: Double, decimal: String = "") -> String {
        let ms = Int((min(1e10, max(seconds, 0)) * 1_000).rounded())
        let time = String(format: "%02d:%02d:%02d", ms / 3_600_000, ms / 60_000 % 60, ms / 1_000 % 60)
        return decimal.isEmpty ? time : time + decimal + String(format: "%03d", ms % 1_000)
    }

    func export(_ format: MeetingFormat) throws -> Data {
        func csv(_ input: String) -> String {
            let dangerous = input.trimmingCharacters(in: .whitespacesAndNewlines).first.map { "=+-@".contains($0) } ?? false
            return "\"" + (dangerous ? "'" : "") + input.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func safe(_ value: String) -> String {
            value.components(separatedBy: .newlines).joined(separator: " ")
                .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        let body: String
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(lines)
        case .csv:
            body = "start,duration,speaker,text\r\n" + lines.map {
                "\($0.start),\($0.duration),\(csv($0.speaker)),\(csv($0.text))"
            }.joined(separator: "\r\n")
        case .srt, .vtt:
            let vtt = format == .vtt
            let decimal = vtt ? "." : ","
            body = (vtt ? "WEBVTT\n\n" : "") + lines.enumerated().map { index, line in
                let start = Self.stamp(line.start, decimal: decimal)
                let end = Self.stamp(line.start + max(0.001, line.duration), decimal: decimal)
                return (vtt ? "" : "\(index+1)\n") + "\(start) --> \(end)\n\(safe(line.speaker)): \(safe(line.text))\n"
            }.joined(separator: "\n")
        case .txt, .md, .pdf:
            let markdown = format == .md
            body = (markdown ? "# " + safe(title) : title) + "\n\n" + lines.map {
                let text = "[\(Self.stamp($0.start))] \($0.speaker): \($0.text)"
                return markdown ? "    " + text.components(separatedBy: .newlines).joined(separator: "\n    ") : text
            }.joined(separator: "\n\n")
            if format == .pdf {
                let bytes = NSMutableData()
                var page = CGRect(x: 0, y: 0, width: 595, height: 842)
                guard let sink = CGDataConsumer(data: bytes),
                      let context = CGContext(consumer: sink, mediaBox: &page, nil) else { throw CocoaError(.fileWriteUnknown) }
                let document = NSAttributedString(string: body, attributes: [.font: NSFont.systemFont(ofSize: 12)])
                let setter = CTFramesetterCreateWithAttributedString(document)
                let path = CGPath(rect: page.insetBy(dx: 40, dy: 48), transform: nil)
                var offset = 0
                while offset < document.length {
                    context.beginPDFPage(nil)
                    let frame = CTFramesetterCreateFrame(setter, CFRange(location: offset, length: 0), path, nil)
                    CTFrameDraw(frame, context)
                    context.endPDFPage()
                    let count = CTFrameGetVisibleStringRange(frame).length
                    guard count > 0 else { throw CocoaError(.fileWriteUnknown) }
                    offset += count
                }
                context.closePDF()
                return bytes as Data
            }
        }
        return Data(body.utf8)
    }
}
