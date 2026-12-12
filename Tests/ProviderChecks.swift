import Foundation
@main enum ProviderChecks {
    static func main() async throws {
        let local = Provider.Configuration(kind: .ollama, model: "qwen3:4b")
        let request = try local.request(text: "Preserve 42", instruction: "Fix spelling", key: "sample")
        precondition(request.url?.absoluteString == "http://127.0.0.1:11434/api/chat")
        precondition(request.value(forHTTPHeaderField: "x-api-key") == nil)
        let hosted = Provider.Configuration(kind: .anthropic, model: "claude-test")
        precondition((try? hosted.request(text: "Preserve 42", instruction: "Fix spelling", key: nil)) == nil)
        let billable = try hosted.request(text: "Preserve 42", instruction: "Fix spelling", key: "sample")
        precondition(billable.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        precondition(!String(decoding: billable.httpBody!, as: UTF8.self).contains("sample"))
        precondition((try? hosted.request(text: "", instruction: "test", key: "sample")) == nil)
        let remote = Provider.Configuration(kind: .ollama, model: "test:cloud")
        precondition((try? remote.request(text: "content", instruction: "test", key: nil)) == nil)
        let models = Data(#"{"models":[{"name":"qwen3:4b","size":1024,"remote_host":"other"}]}"#.utf8)
        precondition(!local.isInstalledLocally(models))
        let allowed = Data(#"{"models":[{"name":"qwen3:4b","size":1024}]}"#.utf8)
        precondition(local.isInstalledLocally(allowed))
        let partial = Data(#"{"done":true,"done_reason":"length","message":{"content":"cut short"}}"#.utf8)
        precondition((try? local.result(partial)) == nil)
        let valid = Data(#"{"content":[{"type":"text","text":"Still 42"}],"stop_reason":"end_turn"}"#.utf8)
        let response = try hosted.result(valid)
        precondition(response == "Still 42")
        print("Provider contract checks passed without network or credentials")
    }
}
