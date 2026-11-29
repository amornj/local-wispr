import AppKit
import AVFoundation
import Combine
import Speech

enum AppPage: String, CaseIterable { case capture = "Capture", history = "History", settings = "Settings" }

@MainActor final class AppState: ObservableObject {
    let preferences: Preferences
    let speech = SpeechService()
    let ollama = OllamaClient()
    @Published var page = AppPage.capture
    @Published var phase = CapturePhase.ready { didSet { onPhaseChange?() } }
    @Published var transcript = ""
    @Published var output = ""
    @Published var notice = ""
    @Published var error = ""
    @Published var delivery = ""
    @Published var level: Float = 0
    @Published var elapsed: TimeInterval = 0
    @Published var history: [DictationEntry] = []
    @Published var models: [OllamaModel] = []
    @Published var ollamaStatus = "Checking Ollama…"
    @Published var ollamaConnected = false
    @Published var refreshing = false
    @Published var microphoneAllowed = false
    @Published var speechAllowed = false
    @Published var accessibilityAllowed = false
    @Published var inputMonitoringAllowed = false
    @Published var onDeviceAvailable = false
    @Published var shortcutAvailable = true
    @Published var fnShortcutAvailable = false
    @Published var holdingFn = false
    @Published var fnPressCount = 0
    @Published var globalFnPressCount = 0
    @Published var lastFnPress: Date?
    var onPhaseChange: (() -> Void)?
    var onReconnectFn: (() -> Void)?
    private var timer: Timer?
    private var started: Date?
    private var sessionID: UUID?
    private var work: Task<Void, Never>?
    private var target: NSRunningApplication?
    private var sessionStyle = CleanupStyle.clean
    private var sessionModel = ""
    private var sessionVocabulary = ""
    private var sessionAutoPaste = true
    private var preferenceObserver: AnyCancellable?
    private var holdState = HoldToDictateState()

    init(preferences: Preferences) {
        self.preferences = preferences
        if preferences.saveHistory { loadHistory() }
        speech.onTranscript = { [weak self] in self?.transcript = $0 }
        speech.onLevel = { [weak self] in self?.level = $0 }
        speech.onComplete = { [weak self] text, warning in self?.recognized(text, warning: warning) }
        preferenceObserver = preferences.$saveHistory.dropFirst().sink { [weak self] enabled in
            guard let self else { return }
            if enabled { self.persistHistory() } else { self.removeSavedHistory() }
        }
    }

    var clock: String { String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60) }
    var wordCount: Int { history.reduce(0) { $0 + $1.wordCount } }
    var savedMinutes: Int { max(0, Int(Double(wordCount) / 40 - history.reduce(0) { $0 + $1.duration } / 60)) }

    func refreshPermissions() {
        microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        speechAllowed = SFSpeechRecognizer.authorizationStatus() == .authorized
        accessibilityAllowed = TextInsertion.hasAccessibility
        inputMonitoringAllowed = TextInsertion.hasInputMonitoring
        onDeviceAvailable = SpeechService.supports(preferences.locale)
    }

    func refreshModels() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            models = try await ollama.models()
            ollamaConnected = true
            ollamaStatus = models.isEmpty ? "No local models installed" : "Ollama connected"
            if !models.contains(where: { $0.name == preferences.model }), let first = models.first { preferences.model = first.name }
        } catch {
            ollamaConnected = false
            ollamaStatus = "Open Ollama to enable cleanup"
        }
    }

    func toggle() {
        switch phase {
        case .ready, .done: begin()
        case .listening: stop()
        default: break
        }
    }

    func fnPressed() {
        fnPressCount += 1
        lastFnPress = Date()
        guard holdState.pressed(in: phase) == .begin else { return }
        holdingFn = true
        begin()
    }

    func fnReleased() {
        holdingFn = false
        switch holdState.released(in: phase) {
        case .finish: stop()
        case .cancel: cancel()
        default: break
        }
    }

    private func resetHold() { holdState.reset(); holdingFn = false }

    func begin() {
        guard !phase.isActive else { return }
        work?.cancel()
        let id = UUID()
        sessionID = id
        target = NSWorkspace.shared.frontmostApplication
        sessionStyle = preferences.style
        sessionModel = preferences.model
        sessionVocabulary = preferences.vocabulary
        sessionAutoPaste = preferences.autoPaste
        transcript = ""; output = ""; notice = ""; error = ""; delivery = ""; elapsed = 0; level = 0
        phase = .preparing
        work = Task { [weak self] in
            guard let self else { return }
            do {
                try await SpeechService.permissions()
                guard !Task.isCancelled, self.sessionID == id else { return }
                self.refreshPermissions()
                try self.speech.start(locale: self.preferences.locale, vocabulary: self.sessionVocabulary)
                self.started = Date()
                self.phase = .listening
                self.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.phase == .listening, let started = self.started else { return }
                        self.elapsed = Date().timeIntervalSince(started)
                        if self.elapsed >= 55 { self.stop() }
                    }
                }
            } catch {
                guard !Task.isCancelled, self.sessionID == id else { return }
                self.speech.cancel()
                self.resetHold()
                self.error = error.localizedDescription
                self.phase = .ready
                self.refreshPermissions()
            }
        }
    }

    func stop() {
        guard phase == .listening else { return }
        resetHold()
        if let started { elapsed = Date().timeIntervalSince(started) }
        timer?.invalidate(); timer = nil
        phase = .finishing
        speech.stop()
    }

    func cancel() {
        guard phase != .sending else { return }
        resetHold()
        sessionID = nil
        work?.cancel(); work = nil
        timer?.invalidate(); timer = nil
        speech.cancel()
        phase = .ready
        transcript = ""; output = ""; elapsed = 0; level = 0
        notice = "Recording cancelled"
    }

    private func recognized(_ text: String, warning: String?) {
        guard let id = sessionID, phase == .listening || phase == .finishing else { return }
        resetHold()
        timer?.invalidate(); timer = nil
        if let started { elapsed = Date().timeIntervalSince(started) }
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            error = warning ?? "No speech was detected. Check your microphone and try again."
            phase = .ready
            return
        }
        transcript = raw
        notice = warning ?? ""
        phase = sessionStyle == .verbatim ? .sending : .cleaning
        work = Task { [weak self] in
            guard let self else { return }
            let dictionary = DictationDictionary(self.sessionVocabulary)
            var final = dictionary.exactExpansion(raw) ?? dictionary.expand(raw)
            do {
                final = try await self.ollama.clean(raw, style: self.sessionStyle, model: self.sessionModel, vocabulary: self.sessionVocabulary)
            } catch {
                guard !Task.isCancelled, self.sessionID == id else { return }
                self.notice = "Cleanup unavailable. Dictation and dictionary replacements kept. \(error.localizedDescription)"
            }
            guard !Task.isCancelled, self.sessionID == id else { return }
            self.output = final
            let entry = DictationEntry(date: Date(), original: raw, text: final, duration: self.elapsed, style: self.sessionStyle, model: self.sessionModel)
            self.history.insert(entry, at: 0)
            if self.history.count > 100 { self.history = Array(self.history.prefix(100)) }
            if self.preferences.saveHistory { self.persistHistory() }
            self.phase = .sending
            self.delivery = await TextInsertion.paste(final, into: self.target, copyOnly: !self.sessionAutoPaste)
            self.phase = .done
        }
    }

    func requestPermissions() async {
        do { try await SpeechService.permissions() } catch { self.error = error.localizedDescription }
        refreshPermissions()
    }

    func copyOutput() { guard !output.isEmpty else { return }; TextInsertion.copy(output); delivery = "Copied to clipboard" }
    func clearHistory() { history = []; removeSavedHistory() }
    func deleteEntry(_ id: UUID) { history.removeAll { $0.id == id }; if preferences.saveHistory { persistHistory() } }

    private var historyURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalWispr", isDirectory: true).appendingPathComponent("history.json")
    }
    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        do { history = Array(try JSONDecoder().decode([DictationEntry].self, from: data).prefix(100)) }
        catch { notice = "Saved history could not be read. New dictations are still available." }
    }
    private func persistHistory() {
        do {
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: historyURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch { notice = "Could not save history: \(error.localizedDescription)" }
    }
    private func removeSavedHistory() {
        if FileManager.default.fileExists(atPath: historyURL.path) {
            do { try FileManager.default.removeItem(at: historyURL) }
            catch { notice = "Could not remove saved history: \(error.localizedDescription)" }
        }
    }
}
