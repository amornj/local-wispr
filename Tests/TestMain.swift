import Foundation
import AppKit

struct TestFailure: Error, CustomStringConvertible { let description: String }
func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure(description: message) }
    print("PASS \(message)")
}

final class MockProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))!
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@main struct TestMain {
    static func main() async throws {
        if CommandLine.arguments.contains("--integration") { try await integration(); return }
        try shortcutChecks()
        try transcriptChecks()
        try dictionaryChecks()
        try modelSelectionChecks()
        try await listenerChecks()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockProtocol.self]
        let client = OllamaClient(session: URLSession(configuration: config))
        try check(client.baseURL.host == "127.0.0.1", "Ollama is restricted to loopback")
        MockProtocol.handler = { _ in throw TestFailure(description: "Verbatim must not use Ollama") }
        let original = "Um, keep exactly these words."
        let unchanged = try await client.clean(original, style: .verbatim, model: "unused")
        try check(unchanged == original, "Verbatim bypasses network and preserves original")
        let vocabulary = "CAD: coronary artery disease\nHCM: hypertrophic cardiomyopathy"
        for style in CleanupStyle.allCases {
            for spoken in ["CAD", "Cad.", "C A D", "C.A.D."] {
                let expanded = try await client.clean(spoken, style: style, model: "unused", vocabulary: vocabulary)
                try check(expanded == "coronary artery disease", "\(style.title): \(spoken) becomes only the exact replacement without contacting a model")
            }
        }
        let expandedHCM = try await client.clean("HCM", style: .clean, model: "unused", vocabulary: vocabulary)
        try check(expandedHCM == "hypertrophic cardiomyopathy", "HCM is replaced without a definition or explanation")
        let verbatimExpansion = try await client.clean("The patient has CAD and HCM.", style: .verbatim, model: "unused", vocabulary: vocabulary)
        try check(verbatimExpansion == "The patient has coronary artery disease and hypertrophic cardiomyopathy.", "Verbatim still applies explicit dictionary rules without a network request")
        let unicode = try OllamaClient.decodeEditedText("{\"text\":\"สวัสดีครับ วันนี้มีประชุมตอนบ่ายสาม\"}", original: "สวัสดีครับ วันนี้มีประชุมตอนบ่ายสาม")
        try check(unicode.contains("สวัสดี"), "Thai text survives structured output decoding")
        for bad in ["{}", "{\"text\":\"   \"}", "not JSON", "{\"text\":\"short\"}"] {
            do {
                _ = try OllamaClient.decodeEditedText(bad, original: String(repeating: "keep all my details ", count: 8))
                throw TestFailure(description: "Unsafe cleanup was accepted")
            } catch is LocalWisprError { print("PASS Invalid or truncated output is rejected") }
        }
        MockProtocol.handler = { request in
            try check(request.url?.path == "/api/chat", "Cleanup uses Ollama chat API")
            let data: Data
            if let body = request.httpBody { data = body }
            else if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var bytes = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }; bytes.append(buffer, count: count)
                }
                data = bytes
            } else { throw TestFailure(description: "Missing body") }
            let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            try check(body["think"] as? Bool == false, "Qwen 3 thinking disabled for fast dictation")
            try check(body["stream"] as? Bool == false, "Single structured response requested")
            let content = try JSONSerialization.data(withJSONObject: ["text": "Please send Alex the notes by 3 pm."])
            let response = try JSONSerialization.data(withJSONObject: ["message": ["content": String(data: content, encoding: .utf8)!], "done_reason": "stop"])
            return (200, response)
        }
        let cleaned = try await client.clean("um please send Alex the notes by 3 pm", style: .clean, model: "qwen3.5:0.8b")
        try check(cleaned == "Please send Alex the notes by 3 pm.", "Structured cleanup returns edited transcript")
        MockProtocol.handler = { request in
            var data = request.httpBody ?? Data()
            if data.isEmpty, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }; data.append(buffer, count: count)
                }
            }
            let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            let messages = body["messages"] as! [[String: String]]
            let input = messages.last!["content"]!
            try check(!input.contains("CAD") && !input.contains("HCM"), "Mapped abbreviations are protected before Qwen sees the sentence")
            try check(!messages[0]["content"]!.contains("coronary artery disease"), "Replacement definitions are not supplied as model instructions")
            let edited = input.replacingOccurrences(of: "um the", with: "The")
            let content = try JSONSerialization.data(withJSONObject: ["text": edited])
            return (200, try JSONSerialization.data(withJSONObject: ["message": ["content": String(data: content, encoding: .utf8)!], "done_reason": "stop"]))
        }
        let protected = try await client.clean("um the patient has CAD and HCM.", style: .clean, model: "qwen3.5:0.8b", vocabulary: vocabulary)
        try check(protected == "The patient has coronary artery disease and hypertrophic cardiomyopathy.", "Sentence cleanup restores only the literal dictionary replacements")
        try await downloadChecks(client: client)
        MockProtocol.handler = { _ in (404, Data("{\"error\":\"model missing\"}".utf8)) }
        do {
            _ = try await client.clean(original, style: .clean, model: "qwen2.5:missing")
            throw TestFailure(description: "API failure was ignored")
        } catch let error as LocalWisprError { try check(error.localizedDescription == "model missing", "API errors are surfaced for original-text fallback") }
        MockProtocol.handler = { _ in (200, Data("{\"message\":{\"content\":\"{\\\"text\\\":\\\"Hello\\\"}\"},\"done_reason\":\"length\"}".utf8)) }
        do {
            _ = try await client.clean(original, style: .clean, model: "qwen2.5:0.5b")
            throw TestFailure(description: "Token-limited output was accepted")
        } catch is LocalWisprError { print("PASS Token-limited output is rejected") }
        print("All core checks passed.")
    }

    static func dictionaryChecks() throws {
        let dictionary = DictationDictionary("CAD: coronary artery disease\nHCM → hypertrophic cardiomyopathy\nAlex, OpenAI")
        try check(dictionary.recognitionHints.contains("CAD") && !dictionary.recognitionHints.contains("CAD: coronary artery disease"), "Speech receives individual vocabulary hints, not replacement instructions")
        try check(dictionary.expand("CAD, HCM and cad.") == "coronary artery disease, hypertrophic cardiomyopathy and coronary artery disease.", "Multiple aliases expand literally with sentence punctuation preserved")
        try check(dictionary.expand("CADENCE AutoCAD") == "CADENCE AutoCAD", "Aliases never replace substrings inside larger words")
        let protected = dictionary.protect("CAD and HCM")
        let restored = try protected.restore(protected.masked)
        try check(restored == "coronary artery disease and hypertrophic cardiomyopathy", "Protected replacements are restored exactly")
        do {
            _ = try protected.restore("CAD is a medical condition that refers to Coronary Artery Disease.")
            throw TestFailure(description: "The model's explanation escaped dictionary protection")
        } catch is LocalWisprError { print("PASS A model response that discards protected terms is rejected for literal fallback") }
        let many = dictionary.protect(Array(repeating: "CAD", count: 12).joined(separator: ", "))
        let restoredMany = try many.restore(many.masked)
        try check(restoredMany == Array(repeating: "coronary artery disease", count: 12).joined(separator: ", "), "More than ten protected terms restore without token collisions")
        try check(DictationDictionary("CAD: HCM\nHCM: hypertrophic cardiomyopathy").expand("CAD") == "HCM", "Expansions are non-recursive literal replacements")
        try check(DictationDictionary("ABC: short\nABC test: long").expand("ABC test ABC") == "long short", "Longer phrase aliases take priority")
        try check(DictationDictionary("x -> literal $1 \\value").expand("x") == "literal $1 \\value", "Replacement text is never treated as a regex template")
        try check(DictationDictionary("CAD: old\ncad = coronary artery disease").exactExpansion("CAD") == "coronary artery disease", "Last duplicate alias wins case-insensitively")
        let updated = DictationDictionary.adding("CAD: coronary artery disease", to: "Alex, OpenAI\nCAD: old\nHCM: hypertrophic cardiomyopathy")
        try check(updated.contains("Alex, OpenAI") && !updated.contains("CAD: old") && DictationDictionary(updated).exactExpansion("CAD") == "coronary artery disease", "Configuring a rule preserves other dictionary entries")
    }

    static func modelSelectionChecks() throws {
        let q25 = OllamaModel(name: "qwen2.5:0.5b", size: 397_000_000)
        let q35 = OllamaModel(name: "qwen3.5:0.8b", size: 1_200_000_000)
        let only25 = QwenModelSelection.available([q25])
        try check(QwenModelSelection.selected(current: "qwen3.5:0.8b", available: only25) == q25.name, "Only Qwen 2.5 installed: automatically select Qwen 2.5")
        let both = QwenModelSelection.available([q25, q35])
        try check(both.map(\.name) == [q35.name, q25.name], "Both installed Qwen families remain available to choose")
        try check(QwenModelSelection.selected(current: "", available: both) == q35.name, "Fresh setup prefers installed Qwen 3.5")
        try check(QwenModelSelection.selected(current: q25.name, available: both) == q25.name, "Adding Qwen 3.5 preserves an existing Qwen 2.5 selection")
        try check(QwenModelSelection.selected(current: q35.name, available: []) == "", "No installed model produces no phantom selection")
        let remote = OllamaModel(name: "qwen3.5:0.8b", size: 10, remoteHost: "https://example.invalid")
        let cloud = OllamaModel(name: "qwen3.5:397b-cloud", size: 10)
        let embedding = OllamaModel(name: "qwen2.5:embedding", size: 10, capabilities: ["embedding"])
        let other = OllamaModel(name: "llama3:latest", size: 10)
        try check(QwenModelSelection.available([remote, cloud, embedding, other, q25]).map(\.name) == [q25.name], "Cloud, remote, embedding, and non-Qwen entries are excluded")
        let progress = try JSONDecoder().decode(ModelPullProgress.self, from: Data("{\"status\":\"pulling layer\",\"total\":100,\"completed\":25}".utf8))
        try check(progress.fraction == 0.25, "Download progress decodes from Ollama streaming events")
        let failure = try JSONDecoder().decode(ModelPullProgress.self, from: Data("{\"error\":\"disk full\"}".utf8))
        try check(failure.error == "disk full" && failure.fraction == nil, "Download failures decode without a misleading completion state")
    }

    @MainActor static func downloadChecks(client: OllamaClient) async throws {
        MockProtocol.handler = { request in
            try check(request.url?.path == "/api/pull", "Downloads use the local Ollama pull API")
            let lines = "{\"status\":\"pulling manifest\"}\n{\"status\":\"pulling weights\",\"total\":100,\"completed\":50}\n{\"status\":\"success\"}\n"
            return (200, Data(lines.utf8))
        }
        var updates: [ModelPullProgress] = []
        try await client.pull(.qwen25) { updates.append($0) }
        try check(updates.count == 3 && updates.last?.status == "success" && updates.last?.fraction == 1, "Streaming downloads report progress and finish only on success")
        MockProtocol.handler = { _ in (200, Data("{\"error\":\"disk full\"}\n".utf8)) }
        do {
            try await client.pull(.qwen35) { _ in }
            throw TestFailure(description: "A failed download was treated as complete")
        } catch let error as LocalWisprError { try check(error.localizedDescription == "disk full", "Download errors reach the setup UI") }
        MockProtocol.handler = { _ in (200, Data("{\"status\":\"pulling weights\",\"total\":100,\"completed\":50}\n".utf8)) }
        do {
            try await client.pull(.qwen25) { _ in }
            throw TestFailure(description: "A truncated download was treated as complete")
        } catch is LocalWisprError { print("PASS Interrupted downloads require retry instead of falsely showing Installed") }
    }

    static func shortcutChecks() throws {
        var fn = FnKeyState()
        try check(fn.update(keyCode: 126, functionIsDown: true) == nil, "Arrow-key function flags do not trigger Fn dictation")
        try check(fn.update(keyCode: 63, functionIsDown: true) == .pressed, "Fn down starts one hold")
        try check(fn.update(keyCode: 63, functionIsDown: true) == nil, "Repeated Fn-down events are ignored")
        try check(fn.update(keyCode: 56, functionIsDown: false) == nil && fn.isDown, "Other modifier events cannot release Fn")
        try check(fn.update(keyCode: 63, functionIsDown: false) == .released, "Fn up ends the hold")
        try check(fn.release() == nil, "Duplicate Fn release is ignored")

        var hold = HoldToDictateState()
        try check(hold.pressed(in: .ready) == .begin, "Holding Fn starts idle dictation")
        try check(hold.released(in: .listening) == .finish, "Releasing Fn finishes its own dictation")
        try check(hold.pressed(in: .done) == .begin, "Fn can start another completed dictation")
        try check(hold.released(in: .preparing) == .cancel && !hold.ownsCapture, "Release during permission or microphone setup cancels pending capture")
        for phase in [CapturePhase.preparing, .listening, .finishing, .cleaning, .sending] {
            try check(hold.pressed(in: phase) == nil && hold.released(in: .listening) == nil, "Fn does not take over a toggle recording or busy phase: \(phase)")
        }
        _ = hold.pressed(in: .ready)
        hold.reset()
        try check(hold.released(in: .listening) == nil, "Old Fn release cannot stop a new toggle recording after cancellation")
        _ = hold.pressed(in: .ready)
        try check(hold.released(in: .cleaning) == nil && !hold.ownsCapture, "Release after automatic finish does not cancel cleanup")
        _ = fn.update(keyCode: 63, functionIsDown: true)
        try check(fn.release() == .released && !fn.isDown, "Sleep or permission loss can safely finish a hold")
    }

    static func transcriptChecks() throws {
        var live = StreamingTranscript()
        live.update("Please send", start: 0, end: 0.7, utteranceComplete: false)
        live.update("Please send the report", start: 0, end: 1.8, utteranceComplete: false)
        try check(live.text == "Please send the report", "Growing partials replace the current hypothesis without duplication")
        live.update("Please send the report.", start: 0, end: 1.8, utteranceComplete: true)
        live.update("Include", start: 4, end: 4.5, utteranceComplete: false)
        try check(live.text == "Please send the report. Include", "First sentence survives the first words after a pause")
        live.update("Include the budget.", start: 4, end: 5.7, utteranceComplete: true)
        live.update("", start: nil, end: nil, utteranceComplete: true)
        try check(live.text == "Please send the report. Include the budget.", "Empty final callback after silence preserves every sentence")
        live.update("Include the budget.", start: 4, end: 5.7, utteranceComplete: true)
        try check(live.text == "Please send the report. Include the budget.", "Repeated utterance-final callback is not appended twice")
        live.update("Include the budget", start: 4, end: 5.7, utteranceComplete: false)
        try check(live.text == "Please send the report. Include the budget.", "A completed utterance replayed as a partial is not duplicated")

        var reset = StreamingTranscript()
        reset.update("First sentence.", start: 0, end: 1, utteranceComplete: true)
        reset.update("Second", start: 0, end: 0.4, utteranceComplete: false)
        reset.update("Second sentence.", start: 0, end: 1.2, utteranceComplete: true)
        try check(reset.text == "First sentence. Second sentence.", "Utterance metadata preserves text even when the recognizer resets timestamps")
        reset.beginNewRequest()
        reset.update("Third sentence.", start: 0, end: 1.1, utteranceComplete: true)
        try check(reset.text == "First sentence. Second sentence. Third sentence.", "Rotating a finalized recognition request preserves earlier utterances")

        var repeated = StreamingTranscript()
        repeated.update("Yes.", start: 0, end: 0.5, utteranceComplete: true)
        repeated.update("Yes", start: 3, end: 3.3, utteranceComplete: false)
        repeated.update("Yes.", start: 3, end: 3.5, utteranceComplete: true)
        try check(repeated.text == "Yes. Yes.", "Intentionally repeated sentences are retained")

        var cumulative = StreamingTranscript()
        cumulative.update("First sentence.", start: 0, end: 1, utteranceComplete: true)
        cumulative.update("First sentence. Second", start: 0, end: 3.4, utteranceComplete: false)
        cumulative.update("First sentence. Second sentence.", start: 0, end: 4, utteranceComplete: true)
        try check(cumulative.text == "First sentence. Second sentence.", "Normal cumulative results do not duplicate earlier sentences")

        var resumed = StreamingTranscript()
        resumed.update("First sentence.", start: 0, end: 1, utteranceComplete: true)
        resumed.update("Second sentence.", start: 3, end: 4, utteranceComplete: true)
        resumed.update("First sentence. Second sentence. Third sentence.", start: 0, end: 7, utteranceComplete: true)
        try check(resumed.text == "First sentence. Second sentence. Third sentence.", "A cumulative final result coalesces previously separate utterances")

        var revisions = StreamingTranscript()
        revisions.update("Meet on Monday", start: 0, end: 1.5, utteranceComplete: false)
        revisions.update("Meet on Tuesday.", start: 0, end: 1.6, utteranceComplete: true)
        revisions.update("Meet on Thursday.", start: 0, end: 1.6, utteranceComplete: true)
        try check(revisions.text == "Meet on Thursday.", "Same-audio revisions correct words without duplicating the sentence")

        var untimedBoundary = StreamingTranscript()
        untimedBoundary.update("Keep this.", start: 0, end: 1, utteranceComplete: false)
        untimedBoundary.update("And this.", start: 4, end: 5, utteranceComplete: false)
        try check(untimedBoundary.text == "Keep this. And this.", "Disjoint audio timings preserve text when boundary metadata is missing")

        var thai = StreamingTranscript()
        thai.update("สวัสดีครับ", start: 0, end: 1, utteranceComplete: true)
        thai.update("วันนี้มีประชุม", start: 0, end: 1.2, utteranceComplete: false)
        thai.update("วันนี้มีประชุมตอนบ่ายสาม", start: 0, end: 2, utteranceComplete: true)
        try check(thai.text == "สวัสดีครับ วันนี้มีประชุมตอนบ่ายสาม", "Thai utterances survive a pause and partial revisions")
    }

    @MainActor static func listenerChecks() async throws {
        let listener = FnHoldShortcut()
        var presses = 0
        var releases = 0
        listener.onPress = { presses += 1 }
        listener.onRelease = { releases += 1 }
        func event(_ code: CGKeyCode, down: Bool) throws -> NSEvent {
            guard let cg = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw TestFailure(description: "Could not construct a test event")
            }
            cg.type = .flagsChanged
            cg.flags = down ? .maskSecondaryFn : []
            guard let event = NSEvent(cgEvent: cg) else { throw TestFailure(description: "Could not convert a test event to AppKit") }
            return event
        }
        // Event objects stay inside this test; nothing is posted to macOS.
        listener.handle(try event(63, down: true))
        listener.handle(try event(63, down: true))
        listener.handle(try event(126, down: false))
        try await Task.sleep(nanoseconds: 30_000_000)
        try check(presses == 1 && releases == 0, "AppKit Fn flags begin a hold without a premature release")
        listener.handle(try event(63, down: false))
        listener.handle(try event(63, down: false))
        try await Task.sleep(nanoseconds: 30_000_000)
        try check(presses == 1 && releases == 1, "AppKit Fn release finishes once across duplicate notifications")
    }

    static func integration() async throws {
        let client = OllamaClient()
        let models = try await client.models()
        try check(models.contains { $0.name == "qwen3.5:0.8b" }, "Qwen 3.5 detected in local Ollama")
        try check(models.contains { $0.name == "qwen2.5:0.5b" }, "Qwen 2.5 detected in local Ollama")
        for model in ["qwen3.5:0.8b", "qwen2.5:0.5b"] {
            let started = Date()
            let text = try await client.clean("um please send Alex the meeting notes by 3 pm tomorrow and include the budget of 250 dollars", style: .clean, model: model)
            try check(text.contains("Alex") && text.contains("250") && text.lowercased().contains("tomorrow"), "\(model) preserves names, numbers, and dates")
            print("\(model) [\(String(format: "%.2f", Date().timeIntervalSince(started)))s]: \(text)")
            let sentence = try await client.clean("the patient has CAD and HCM", style: .clean, model: model, vocabulary: "CAD: coronary artery disease\nHCM: hypertrophic cardiomyopathy")
            try check(sentence.contains("coronary artery disease") && sentence.contains("hypertrophic cardiomyopathy") && !sentence.lowercased().contains("is a medical condition"), "\(model) preserves exact dictionary replacements within a sentence")
            print("\(model) dictionary: \(sentence)")
        }
    }
}
