import AppKit
import AVFoundation
import Speech

// A request can finish at an utterance boundary while the microphone keeps
// running. Route subsequent audio to its replacement request safely.
private final class SpeechAudioFeed {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    func replace(with request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); self.request = request; lock.unlock()
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let request = self.request; lock.unlock()
        request?.append(buffer)
    }
}

@MainActor final class SpeechService {
    var onTranscript: ((String) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onComplete: ((String, String?) -> Void)?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var currentID: UUID?
    private var transcript = StreamingTranscript()
    private let audioFeed = SpeechAudioFeed()
    private var requestID: UUID?
    private var acceptingAudio = false
    private var vocabulary: [String] = []
    private var deadline: DispatchWorkItem?
    private var tapInstalled = false

    static func permissions() async throws {
        let microphone = await withCheckedContinuation { continuation in
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: continuation.resume(returning: true)
            case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { continuation.resume(returning: $0) }
            default: continuation.resume(returning: false)
            }
        }
        guard microphone else { throw LocalWisprError.message("Allow Microphone access for Local Wispr in System Settings → Privacy & Security → Microphone.") }
        let speech = await withCheckedContinuation { continuation in
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            } else { continuation.resume(returning: SFSpeechRecognizer.authorizationStatus()) }
        }
        guard speech == .authorized else { throw LocalWisprError.message("Allow Speech Recognition for Local Wispr in System Settings → Privacy & Security → Speech Recognition.") }
    }

    static func supports(_ locale: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: locale))?.supportsOnDeviceRecognition == true
    }

    func start(locale: String, vocabulary: String) throws {
        cancel()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.supportsOnDeviceRecognition else {
            throw LocalWisprError.message("On-device speech is not installed for this language. Enable it in System Settings → Keyboard → Dictation, let the language download, then try again. You can also choose another language in Settings.")
        }
        guard recognizer.isAvailable else { throw LocalWisprError.message("The on-device speech recognizer is unavailable. Check your Dictation language in System Settings → Keyboard → Dictation.") }
        self.recognizer = recognizer
        let engine = AVAudioEngine()
        self.vocabulary = Array(DictationDictionary(vocabulary).recognitionHints.prefix(100))
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw LocalWisprError.message("No microphone is available. Choose an input in System Settings → Sound.") }
        let id = UUID()
        self.currentID = id
        self.transcript = StreamingTranscript()
        self.engine = engine
        self.acceptingAudio = true
        beginRequest(sessionID: id)
        let audioFeed = self.audioFeed
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            audioFeed.append(buffer)
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var energy: Float = 0
            for index in 0..<count { energy += channel[index] * channel[index] }
            let level = min(1, sqrt(energy / Float(count)) * 8)
            DispatchQueue.main.async {
                guard let self, self.currentID == id else { return }
                self.onLevel?(level)
            }
        }
        tapInstalled = true
        engine.prepare()
        do { try engine.start() } catch { cancel(); throw error }
    }

    private func beginRequest(sessionID: UUID) {
        guard let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = vocabulary
        let requestID = UUID()
        self.requestID = requestID
        self.request = request
        transcript.beginNewRequest()
        audioFeed.replace(with: request)
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.currentID == sessionID, self.requestID == requestID else { return }
                if let result {
                    let hypothesis = result.bestTranscription
                    let segments = hypothesis.segments
                    let first = segments.first?.timestamp
                    let last = segments.last.map { $0.timestamp + $0.duration }
                    let utteranceComplete = result.isFinal || (result.speechRecognitionMetadata?.speechDuration ?? 0) > 0
                    let full = self.transcript.update(hypothesis.formattedString, start: first, end: last, utteranceComplete: utteranceComplete)
                    self.onTranscript?(full)
                    if result.isFinal {
                        if self.acceptingAudio {
                            // Silence may finalize a request. It must not stop
                            // the user's recording or discard prior sentences.
                            self.beginRequest(sessionID: sessionID)
                        } else { self.complete(warning: nil) }
                        return
                    }
                }
                if let error {
                    self.complete(warning: self.transcript.text.isEmpty ? error.localizedDescription : "Speech recognition ended early. The words recognized so far were kept.")
                }
            }
        }
    }

    func stop() {
        guard currentID != nil else { return }
        acceptingAudio = false
        stopAudio()
        request?.endAudio()
        // The recognition service occasionally omits a final callback. Keep the last partial result.
        let id = currentID
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.currentID == id else { return }
            self.complete(warning: nil)
        }
        deadline?.cancel()
        deadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
    }

    func cancel() {
        currentID = nil
        requestID = nil
        acceptingAudio = false
        deadline?.cancel()
        deadline = nil
        stopAudio()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        transcript = StreamingTranscript()
    }

    private func stopAudio() {
        audioFeed.replace(with: nil)
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
        engine = nil
        onLevel?(0)
    }

    private func complete(warning: String?) {
        guard currentID != nil else { return }
        let text = transcript.text
        cancel()
        onComplete?(text, warning)
    }
}
