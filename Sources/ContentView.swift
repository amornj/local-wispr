import SwiftUI
import AppKit
import AVFoundation
import Speech

enum Palette {
    static let background = Color(red: 0.055, green: 0.071, blue: 0.068)
    static let sidebar = Color(red: 0.071, green: 0.090, blue: 0.084)
    static let card = Color(red: 0.090, green: 0.113, blue: 0.105)
    static let accent = Color(red: 0.64, green: 0.91, blue: 0.73)
    static let secondary = Color(red: 0.54, green: 0.61, blue: 0.57)
    static let line = Color.white.opacity(0.075)
}

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Palette.line).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch state.page {
                        case .capture: capture
                        case .history: history
                        case .settings: settings
                        }
                    }.padding(30)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 700)
        .background(Palette.background)
        .foregroundStyle(Color.white.opacity(0.92))
        .tint(Palette.accent)
        .preferredColorScheme(.dark)
        .onAppear { state.refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshPermissions()
            Task { await state.refreshModels() }
        }
        .onChange(of: preferences.locale) { state.refreshPermissions() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("local wispr").font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text("A quieter way to write").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                }
            }.padding(.top, 35).padding(.bottom, 43)
            Text("WORKSPACE").font(.system(size: 9, weight: .semibold)).tracking(1.8).foregroundStyle(Palette.secondary).padding(.leading, 12).padding(.bottom, 12)
            ForEach(AppPage.allCases, id: \.self) { page in
                Button { state.page = page } label: {
                    HStack(spacing: 11) {
                        Image(systemName: icon(for: page)).frame(width: 18)
                        Text(page.rawValue).font(.system(size: 13, weight: state.page == page ? .semibold : .medium))
                        Spacer()
                        if state.page == page { Circle().fill(Palette.accent).frame(width: 5, height: 5) }
                    }
                    .foregroundStyle(state.page == page ? Palette.accent : Palette.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 12)
                    .background(state.page == page ? Palette.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain).padding(.bottom, 4)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(state.ollamaConnected ? Palette.accent : .orange).frame(width: 5, height: 5)
                    Text(state.ollamaConnected ? "LOCAL ENGINE ONLINE" : "LOCAL ENGINE OFFLINE").font(.system(size: 9, weight: .medium)).tracking(0.8)
                }.foregroundStyle(Palette.secondary)
                Text(preferences.model.isEmpty ? "Choose a Qwen model" : preferences.model).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.7))
                Text("Your words stay with you.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Palette.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 11))
            HStack(spacing: 6) {
                Image(systemName: "lock.shield").font(.system(size: 11))
                Text("PRIVATE BY DESIGN").font(.system(size: 8, weight: .medium)).tracking(1.2)
            }.foregroundStyle(Palette.secondary).padding(.top, 20).padding(.bottom, 8).frame(maxWidth: .infinity)
        }.padding(.horizontal, 17).padding(.bottom, 24).frame(width: 203).background(Palette.sidebar)
    }

    private var header: some View {
        HStack {
            Text(state.page.rawValue).font(.system(size: 13, weight: .medium))
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(Palette.accent).frame(width: 4, height: 4)
                Text("ON THIS MAC").font(.system(size: 9, weight: .medium)).tracking(1.2)
            }.foregroundStyle(Palette.accent).padding(.horizontal, 10).padding(.vertical, 6)
                .background(Palette.accent.opacity(0.06), in: Capsule()).overlay(Capsule().stroke(Palette.accent.opacity(0.15)))
        }.padding(.horizontal, 30).frame(height: 67).overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private var capture: some View {
        Group {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Less typing. More thinking.").font(.system(size: 25, weight: .medium, design: .rounded))
                    Text("Speak naturally. Let your thoughts find their words.").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                Image(systemName: "sparkle").foregroundStyle(Palette.accent.opacity(0.5)).font(.system(size: 20)).padding(.top, 3)
            }
            if !state.error.isEmpty {
                message(state.error, icon: "exclamationmark.triangle", color: .orange)
            }
            if !state.shortcutAvailable {
                message("⌃⌥Space is used by another app. Free that shortcut, then restart Local Wispr. The record button still works.", icon: "keyboard", color: .orange)
            }
            if state.models.isEmpty || state.downloadingModel != nil || !state.ollamaConnected { modelSetupCard }
            captureCard
            HStack(spacing: 12) {
                stat(value: "\(state.history.count)", label: "dictations", icon: "waveform")
                stat(value: "\(state.wordCount)", label: "words captured", icon: "text.alignleft")
                stat(value: "~\(state.savedMinutes) min", label: "typing time saved", icon: "leaf")
            }
            if !state.transcript.isEmpty || !state.output.isEmpty { transcriptCard }
            if !state.notice.isEmpty { message(state.notice, icon: "info.circle", color: Palette.secondary) }
            if !state.microphoneAllowed || !state.speechAllowed {
                setupCard
            }
            HStack(spacing: 16) {
                Label("On-device Apple speech", systemImage: "cpu")
                Image(systemName: "arrow.right").font(.system(size: 9))
                Label("Local Qwen cleanup", systemImage: "sparkles")
                Image(systemName: "arrow.right").font(.system(size: 9))
                Label("Your words, anywhere", systemImage: "text.cursor")
            }.font(.system(size: 10)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
    }

    private var captureCard: some View {
        VStack(spacing: 0) {
            HStack {
                Label(preferences.style.title.uppercased(), systemImage: preferences.style == .verbatim ? "text.quote" : "sparkles")
                    .font(.system(size: 9, weight: .medium)).tracking(1).foregroundStyle(Palette.secondary)
                Spacer()
                Text(languageName(preferences.locale)).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }.padding(20)
            ZStack {
                Circle().stroke(Palette.accent.opacity(0.025), lineWidth: 1).frame(width: 154, height: 154)
                Circle().stroke(Palette.accent.opacity(0.06), lineWidth: 1).frame(width: 126, height: 126)
                Circle().fill(Palette.accent.opacity(state.phase == .listening ? 0.14 : 0.065)).frame(width: 98, height: 98)
                if state.phase == .preparing || state.phase == .finishing || state.phase == .cleaning || state.phase == .sending {
                    ProgressView().controlSize(.large).tint(Palette.accent)
                } else if state.phase == .done {
                    Image(systemName: "checkmark").font(.system(size: 33, weight: .light)).foregroundStyle(Palette.accent)
                } else {
                    WaveformView(level: state.level, active: state.phase == .listening, bars: 9).frame(width: 57, height: 43)
                }
            }.frame(height: 155)
            Text(state.phase.title).font(.system(size: 20, weight: .medium, design: .rounded)).padding(.top, 8)
            Text(state.phase == .listening ? "\(state.clock) / 00:55   ·   \(state.holdingFn ? "Release Fn to finish" : "Press the shortcut again to finish")" : state.phase == .done ? state.delivery : "Click to record, toggle the shortcut, or hold Fn")
                .font(.system(size: 11)).foregroundStyle(Palette.secondary).padding(.top, 9)
            HStack(spacing: 10) {
                Button(action: state.toggle) {
                    HStack(spacing: 8) {
                        Image(systemName: state.phase == .listening ? "stop.fill" : "mic.fill").font(.system(size: 12))
                        Text(state.phase == .listening ? "Finish dictation" : "Start dictation").font(.system(size: 12, weight: .semibold))
                    }.foregroundStyle(Palette.background).padding(.horizontal, 23).frame(height: 39)
                        .background(Palette.accent, in: Capsule())
                }.buttonStyle(.plain).disabled(state.phase.isActive && state.phase != .listening)
                    .opacity(state.phase.isActive && state.phase != .listening ? 0.4 : 1)
                    .accessibilityIdentifier("record-button")
                if state.phase.isActive && state.phase != .sending {
                    Button("Cancel", action: state.cancel).buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
            }.padding(.top, 22)
            HStack(spacing: 5) {
                Text("⌃").keyboardKey(); Text("⌥").keyboardKey(); Text("space").keyboardKey()
                Text("to start & stop").font(.system(size: 10)).foregroundStyle(Palette.secondary).padding(.leading, 4)
                Text("or hold").font(.system(size: 10)).foregroundStyle(Palette.secondary).padding(.leading, 7)
                Text("Fn").keyboardKey()
            }.padding(.top, 14).padding(.bottom, 24)
            Text(state.fnShortcutAvailable ? "Fn is available in every app" : "Fn works in this window · Input Monitoring enables other apps")
                .font(.system(size: 9)).foregroundStyle(Palette.secondary).padding(.bottom, 15)
        }.frame(maxWidth: .infinity).background {
            RoundedRectangle(cornerRadius: 17).fill(
                LinearGradient(colors: [Color(red: 0.105, green: 0.145, blue: 0.121), Palette.card], startPoint: .top, endPoint: .bottom)
            )
        }.overlay(RoundedRectangle(cornerRadius: 17).stroke(Palette.accent.opacity(0.10)))
    }

    private var transcriptCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(state.output.isEmpty ? "LIVE TRANSCRIPT" : "YOUR WORDS").font(.system(size: 9, weight: .medium)).tracking(1.5).foregroundStyle(Palette.secondary)
                Spacer()
                if !state.output.isEmpty {
                    Button(action: state.copyOutput) { Label("Copy", systemImage: "doc.on.doc").font(.system(size: 11)) }.buttonStyle(.plain).foregroundStyle(Palette.accent)
                }
            }
            Text(state.output.isEmpty ? state.transcript : state.output).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if !state.output.isEmpty && state.output != state.transcript {
                DisclosureGroup("Original transcript") {
                    Text(state.transcript).font(.system(size: 12)).foregroundStyle(Palette.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 7)
                }.font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
        }.padding(20).cardStyle()
    }

    private var setupCard: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "hand.wave").font(.system(size: 20)).foregroundStyle(Palette.accent).padding(.top, 2)
            VStack(alignment: .leading, spacing: 7) {
                Text("Make room for your voice").font(.system(size: 13, weight: .medium))
                Text("Allow microphone and speech access to get started. Your audio is processed on this Mac.")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Enable voice") {
                Task { await state.requestPermissions() }
            }.buttonStyle(.bordered).controlSize(.small).tint(Palette.accent).disabled(state.phase.isActive)
        }.padding(18).cardStyle()
    }

    private var history: some View {
        Group {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text("A few things you’ve said.").font(.system(size: 25, weight: .medium, design: .rounded))
                    Text(preferences.saveHistory ? "Saved only on this Mac. Your last 100 dictations." : "This session only. Turn on saved history in Settings to keep it.")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                if !state.history.isEmpty { Button("Clear all", role: .destructive, action: state.clearHistory).controlSize(.small) }
            }
            if state.history.isEmpty {
                VStack(spacing: 15) {
                    Image(systemName: "text.bubble").font(.system(size: 35, weight: .ultraLight)).foregroundStyle(Palette.accent)
                    Text("Your next thought starts here.").font(.system(size: 17, design: .rounded))
                    Text("Record a dictation and it will appear here.").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    Button("Go to Capture") { state.page = .capture }.controlSize(.small)
                }.frame(maxWidth: .infinity).padding(.vertical, 100).cardStyle()
            } else {
                ForEach(state.history) { entry in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute()).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                            Spacer()
                            Text(entry.style.title).font(.system(size: 9)).foregroundStyle(Palette.accent).padding(.horizontal, 8).padding(.vertical, 4).background(Palette.accent.opacity(0.08), in: Capsule())
                            Button { TextInsertion.copy(entry.text) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).help("Copy dictation")
                            Button { state.deleteEntry(entry.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Palette.secondary).help("Delete dictation")
                        }
                        Text(entry.text).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                        HStack {
                            Text("\(entry.wordCount) words · \(Int(entry.duration)) seconds")
                            Spacer()
                            Text(entry.model)
                        }.font(.system(size: 10)).foregroundStyle(Palette.secondary)
                        if entry.original != entry.text {
                            DisclosureGroup("Original transcript") { Text(entry.original).textSelection(.enabled).padding(.top, 7) }.font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        }
                    }.padding(20).cardStyle()
                }
            }
        }
    }

    private var settings: some View {
        Group {
            VStack(alignment: .leading, spacing: 7) {
                Text("Make it sound like you.").font(.system(size: 25, weight: .medium, design: .rounded))
                Text("Small preferences. Everything stays local.").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            settingsGroup("WRITING STYLE", icon: "sparkles") {
                ForEach(CleanupStyle.allCases) { style in
                    Button { preferences.style = style } label: {
                        HStack(spacing: 12) {
                            Image(systemName: preferences.style == style ? "largecircle.fill.circle" : "circle").foregroundStyle(preferences.style == style ? Palette.accent : Palette.secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(style.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                                Text(style.subtitle).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                        }.padding(12).background(preferences.style == style ? Palette.accent.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }
            settingsGroup("LOCAL ENGINE", icon: "cpu") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Cleanup model").font(.system(size: 13))
                        Text(state.ollamaStatus).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    if !state.models.isEmpty {
                        Picker("Model", selection: $preferences.model) {
                            ForEach(state.models) { model in Text("\(model.name) · \(model.sizeLabel)").tag(model.name) }
                        }.labelsHidden().frame(width: 230)
                    }
                    Button { Task { await state.refreshModels() } } label: { Image(systemName: "arrow.clockwise") }.disabled(state.refreshing).help("Refresh installed models")
                }
                Divider().overlay(Palette.line).padding(.vertical, 8)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Speech language").font(.system(size: 13))
                        Text(state.onDeviceAvailable ? "On-device speech is available" : "Enable this language in macOS Keyboard → Dictation")
                            .font(.system(size: 11)).foregroundStyle(state.onDeviceAvailable ? Palette.secondary : .orange)
                    }
                    Spacer()
                    Picker("Language", selection: $preferences.locale) {
                        ForEach(Self.languages, id: \.0) { id, name in Text(name).tag(id) }
                    }.labelsHidden().frame(width: 200)
                }
                Text("Apple recognizes speech on this Mac. Qwen edits the text locally. Recordings finish at 55 seconds; audio is never saved.")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondary).lineSpacing(3).padding(.top, 12)
            }
            modelSetupCard
            settingsGroup("YOUR DICTIONARY", icon: "character.book.closed") {
                Text("Exact replacements: one per line, using abbreviation: replacement. Names and spelling hints can still be separated with commas.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                Text("CAD: coronary artery disease\nHCM: hypertrophic cardiomyopathy").font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.accent)
                TextEditor(text: $preferences.vocabulary).font(.system(size: 12)).scrollContentBackground(.hidden)
                    .padding(8).frame(height: 110).background(Palette.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.line))
                Text("Say “CAD” to output only “coronary artery disease”. No definition or explanation. Replacements work in every writing style.")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }
            settingsGroup("WORKFLOW & PRIVACY", icon: "lock.shield") {
                Toggle(isOn: $preferences.autoPaste) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paste into the active app").font(.system(size: 13))
                        Text("Uses ⌘V and restores your clipboard. Turn off for copy only.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                }.toggleStyle(.switch).controlSize(.small)
                Divider().overlay(Palette.line).padding(.vertical, 8)
                Toggle(isOn: $preferences.saveHistory) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep dictation history on this Mac").font(.system(size: 13))
                        Text("Off by default. Turning off removes saved history from disk.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                }.toggleStyle(.switch).controlSize(.small)
                Divider().overlay(Palette.line).padding(.vertical, 8)
                HStack {
                    Text("Toggle dictation").font(.system(size: 13))
                    Spacer()
                    Text("⌃").keyboardKey(); Text("⌥").keyboardKey(); Text("space").keyboardKey()
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hold to dictate").font(.system(size: 13))
                        Text(state.fnShortcutAvailable ? "Hold Fn to start. Release to finish, in any app." : "Fn works in this window. Input Monitoring enables other apps.")
                            .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        if let lastPress = state.lastFnPress {
                            Text("Fn press detected \(lastPress, style: .relative) ago").font(.system(size: 10)).foregroundStyle(Palette.accent)
                        }
                    }
                    Spacer()
                    Text("Fn / 🌐").keyboardKey()
                }
                Text("If macOS also opens emoji or its own dictation, set “Press 🌐 key to” to “Do Nothing” in System Settings → Keyboard.")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondary).lineSpacing(3)
                HStack {
                    Button("Reconnect Fn listener") { state.onReconnectFn?() }.controlSize(.small)
                    Button("Enable Fn in other apps") { TextInsertion.requestInputMonitoring() }.controlSize(.small).disabled(state.fnShortcutAvailable)
                    Button("Open Accessibility Settings") { TextInsertion.requestAccessibility() }.controlSize(.small)
                }
                if !state.accessibilityAllowed {
                    Text("If Local Wispr is already switched on, remove its old entry with −, add the installed app below with +, then switch it on. A local rebuild can require a fresh grant.")
                        .font(.system(size: 11)).foregroundStyle(.orange).lineSpacing(3)
                }
                Button("Show the installed app in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }.font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(Palette.accent)
                Text(Bundle.main.bundlePath).font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.secondary).textSelection(.enabled)
            }
            settingsGroup("MAC PERMISSIONS", icon: "checkmark.shield") {
                permissionRow("Microphone", detail: "Hear your voice", allowed: state.microphoneAllowed) {
                    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { Task { await state.requestPermissions() } }
                    else { TextInsertion.openPrivacy("Privacy_Microphone") }
                }
                permissionRow("Speech Recognition", detail: "Transcribe on this Mac", allowed: state.speechAllowed) {
                    if SFSpeechRecognizer.authorizationStatus() == .notDetermined { Task { await state.requestPermissions() } }
                    else { TextInsertion.openPrivacy("Privacy_SpeechRecognition") }
                }
                permissionRow("Input Monitoring", detail: "Hold Fn to dictate in other apps", allowed: state.inputMonitoringAllowed) { TextInsertion.requestInputMonitoring() }
                permissionRow("Accessibility", detail: "Automatic paste into other apps", allowed: state.accessibilityAllowed) { TextInsertion.requestAccessibility() }
                Button("Refresh permissions") { state.refreshPermissions() }.font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(Palette.accent).padding(.top, 6)
            }
            Text("LOCAL WISPR  1.3 PREVIEW  ·  Universal Mac  ·  No accounts. No cloud API.")
                .font(.system(size: 9)).tracking(0.6).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity).padding(.vertical, 10)
        }.disabled(state.phase.isActive)
    }

    private var modelSetupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("YOUR LOCAL QWEN MODELS", systemImage: "cpu").font(.system(size: 9, weight: .medium)).tracking(1.2).foregroundStyle(Palette.secondary)
                Spacer()
                if state.startingEngine { ProgressView().controlSize(.small) }
            }
            Text(state.models.isEmpty ? "Download a model. Then you’re ready." : "Add another model whenever you like.")
                .font(.system(size: 17, weight: .medium, design: .rounded))
            Text("Already installed Qwen 2.5 or 3.5? Local Wispr finds it automatically. If both are installed, choose either in Settings.")
                .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(DownloadableQwen.allCases) { model in
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").foregroundStyle(Palette.accent).frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.title).font(.system(size: 13, weight: .medium))
                        Text(model.detail).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    if state.models.contains(where: { $0.name == model.rawValue }) {
                        Label("Installed", systemImage: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(Palette.accent)
                    } else {
                        Button(state.downloadingModel == model ? "Downloading…" : "Download") { state.download(model) }
                            .controlSize(.small).disabled(state.downloadingModel != nil || state.startingEngine)
                    }
                }.padding(12).background(Palette.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
            }
            if state.downloadingModel != nil {
                if let fraction = state.downloadFraction { ProgressView(value: fraction).tint(Palette.accent) }
                else { ProgressView().controlSize(.small) }
                HStack {
                    Text(state.downloadStatus).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    Spacer()
                    Button("Cancel download", action: state.cancelDownload).font(.system(size: 10)).buttonStyle(.plain).foregroundStyle(Palette.accent)
                }
            } else if !state.downloadStatus.isEmpty {
                Text(state.downloadStatus).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }
            if !state.ollamaConnected && !state.startingEngine {
                Text(state.ollamaStatus).font(.system(size: 10)).foregroundStyle(.orange)
                Button("Start local engine") { Task { await state.startEngine() } }.controlSize(.small)
            }
            Text("The engine is included. Models download once; your speech and dictations stay on this Mac.")
                .font(.system(size: 10)).foregroundStyle(Palette.secondary)
        }.padding(20).cardStyle()
    }

    private func settingsGroup<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.system(size: 9, weight: .medium)).tracking(1.3).foregroundStyle(Palette.secondary)
            content()
        }.padding(20).cardStyle()
    }

    private func permissionRow(_ title: String, detail: String, allowed: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: allowed ? "checkmark.circle.fill" : "circle").foregroundStyle(allowed ? Palette.accent : Palette.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12))
                Text(detail).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            if allowed { Text("Allowed").font(.system(size: 10)).foregroundStyle(Palette.secondary) }
            else { Button("Enable", action: action).controlSize(.small) }
        }.padding(.vertical, 5)
    }

    private func stat(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 16, weight: .light)).foregroundStyle(Palette.accent.opacity(0.7))
            VStack(alignment: .leading, spacing: 4) {
                Text(value).font(.system(size: 16, weight: .medium, design: .rounded))
                Text(label).font(.system(size: 9)).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
        }.padding(16).frame(maxWidth: .infinity).cardStyle()
    }

    private func message(_ text: String, icon: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
            Text(text).textSelection(.enabled)
            Spacer(minLength: 0)
        }.font(.system(size: 11)).foregroundStyle(color).lineSpacing(3).padding(14).background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
    }
    private func icon(for page: AppPage) -> String { switch page { case .capture: return "waveform"; case .history: return "clock.arrow.circlepath"; case .settings: return "slider.horizontal.3" } }
    private func languageName(_ id: String) -> String { Self.languages.first(where: { $0.0 == id })?.1 ?? id }
    static let languages = [("en-US", "English (US)"), ("en-GB", "English (UK)"), ("en-AU", "English (Australia)"), ("th-TH", "ไทย · Thai"), ("zh-CN", "中文 · Mandarin"), ("zh-TW", "中文 · Taiwan"), ("ja-JP", "日本語 · Japanese"), ("ko-KR", "한국어 · Korean"), ("es-ES", "Español · Spanish"), ("fr-FR", "Français · French"), ("de-DE", "Deutsch · German"), ("it-IT", "Italiano · Italian"), ("pt-BR", "Português · Brazil"), ("vi-VN", "Tiếng Việt · Vietnamese"), ("hi-IN", "हिन्दी · Hindi")]
}

extension View {
    func cardStyle() -> some View { background(Palette.card, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.line)) }
    func keyboardKey() -> some View {
        font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Palette.secondary)
            .padding(.horizontal, 6).frame(height: 21).background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.line))
    }
}

struct WaveformView: View {
    let level: Float
    let active: Bool
    var bars = 17
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.07, paused: !active)) { context in
            GeometryReader { geometry in
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<bars, id: \.self) { index in
                        let center = Double(bars - 1) / 2
                        let envelope = 0.25 + 0.75 * (1 - abs(Double(index) - center) / max(center, 1))
                        let wave = 0.3 + 0.7 * abs(sin(context.date.timeIntervalSinceReferenceDate * 5 + Double(index) * 0.8))
                        let height = active ? max(0.12, Double(level) * envelope * wave + 0.12) : 0.18 + envelope * 0.58 * abs(sin(Double(index) * 1.7 + 0.2))
                        Capsule().fill(Palette.accent).frame(maxWidth: .infinity).frame(height: max(3, geometry.size.height * height))
                    }
                }.frame(height: geometry.size.height)
            }
        }
        .accessibilityLabel(active ? "Microphone audio level" : "Voice waveform")
    }
}

struct RecordingHUD: View {
    @ObservedObject var state: AppState
    var body: some View {
        HStack(spacing: 14) {
            if state.phase == .listening {
                Circle().fill(Palette.accent).frame(width: 7, height: 7)
                WaveformView(level: state.level, active: true).frame(width: 67, height: 25)
                Text(state.clock).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.8))
                Button(action: state.stop) { Image(systemName: "stop.circle.fill").font(.system(size: 24)).foregroundStyle(Palette.accent) }.buttonStyle(.plain).help("Finish dictation")
                Button(action: state.cancel) { Image(systemName: "xmark").font(.system(size: 10)).foregroundStyle(Palette.secondary) }.buttonStyle(.plain).help("Cancel dictation")
            } else if state.phase == .done {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent)
                Text(state.delivery.hasPrefix("Sent") ? "Words in place" : "Copied to clipboard").font(.system(size: 12))
            } else {
                ProgressView().controlSize(.small)
                Text(state.phase == .cleaning ? "Qwen is polishing…" : "One moment…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                if state.phase != .sending { Button(action: state.cancel) { Image(systemName: "xmark").font(.system(size: 10)).foregroundStyle(Palette.secondary) }.buttonStyle(.plain) }
            }
        }.padding(.horizontal, 20).frame(height: 56).frame(minWidth: 230)
            .background(Palette.background.opacity(0.96), in: Capsule())
            .overlay(Capsule().stroke(Palette.accent.opacity(0.2)))
            .padding(8).preferredColorScheme(.dark)
    }
}
