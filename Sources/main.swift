import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private let shortcut = GlobalShortcut()
    private let fnShortcut = FnHoldShortcut()
    private let preferences = Preferences()
    private var state: AppState!
    private var dismissHUD: DispatchWorkItem?
    private var diagnosticTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let arguments = CommandLine.arguments
        for index in arguments.indices where arguments[index] == "--dictionary-rule" && arguments.indices.contains(index + 1) {
            preferences.vocabulary = DictationDictionary.adding(arguments[index + 1], to: preferences.vocabulary)
        }
        state = AppState(preferences: preferences)
        installMenu()
        buildWindow()
        buildHUD()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Local Wispr")
        state.onPhaseChange = { [weak self] in self?.updateStatus() }
        shortcut.onPress = { [weak self] in self?.state.toggle() }
        shortcut.register()
        state.shortcutAvailable = shortcut.available
        fnShortcut.onPress = { [weak self] in self?.state.fnPressed() }
        fnShortcut.onRelease = { [weak self] in self?.state.fnReleased() }
        fnShortcut.onGlobalPress = { [weak self] in self?.state.globalFnPressCount += 1 }
        fnShortcut.onAvailabilityChange = { [weak self] in self?.state.fnShortcutAvailable = $0 }
        fnShortcut.onPermissionChange = { [weak self] accessibility, inputMonitoring in
            self?.state.accessibilityAllowed = accessibility
            self?.state.inputMonitoringAllowed = inputMonitoring
        }
        state.onReconnectFn = { [weak self] in self?.fnShortcut.reconnect(); self?.state.refreshPermissions() }
        fnShortcut.register()
        state.fnShortcutAvailable = fnShortcut.available
        if CommandLine.arguments.contains("--show-settings") { state.page = .settings }
        updateStatus()
        showWindow()
        if CommandLine.arguments.contains("--request-accessibility") { TextInsertion.requestAccessibility() }
        if CommandLine.arguments.contains("--request-input-monitoring") { TextInsertion.requestInputMonitoring() }
        Task { await state.startEngine(); state.refreshPermissions() }
        if CommandLine.arguments.contains("--shortcut-status-file") {
            writeShortcutStatus()
            diagnosticTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.writeShortcutStatus() }
            }
        }
    }

    private func writeShortcutStatus() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--shortcut-status-file"), arguments.indices.contains(flag + 1) else { return }
        // Explicit developer diagnostics contain permission booleans and Fn
        // counts only. Never record transcripts, audio, or other typed keys.
        let status: [String: Any] = [
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "appPath": Bundle.main.bundlePath,
            "accessibility": TextInsertion.hasAccessibility,
            "inputMonitoring": TextInsertion.hasInputMonitoring,
            "pasteAccess": TextInsertion.hasPasteAccess,
            "fnMonitorRegistered": fnShortcut.available,
            "fnPressCount": state.fnPressCount,
            "globalFnPressCount": state.globalFnPressCount,
            "toggleShortcut": shortcut.available,
            "phase": state.phase.rawValue
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: status, options: [.sortedKeys, .prettyPrinted]) else { return }
        try? data.write(to: URL(fileURLWithPath: arguments[flag + 1]), options: .atomic)
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1030, height: 810), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Local Wispr"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 900, height: 730)
        window.backgroundColor = NSColor(red: 0.055, green: 0.071, blue: 0.068, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.delegate = self
        window.contentView = NSHostingView(rootView: ContentView(state: state, preferences: preferences))
        window.setFrameAutosaveName("LocalWisprMainWindow")
        window.center()
    }

    private func buildHUD() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 72), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RecordingHUD(state: state))
    }

    private func updateStatus() {
        dismissHUD?.cancel()
        let recording = state.phase == .listening
        statusItem.button?.image = NSImage(systemSymbolName: recording ? "mic.fill" : "waveform", accessibilityDescription: recording ? "Local Wispr is recording" : "Local Wispr")
        statusItem.button?.contentTintColor = recording ? NSColor(red: 0.64, green: 0.91, blue: 0.73, alpha: 1) : nil
        rebuildStatusMenu()
        if state.phase.isActive || state.phase == .done {
            let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
            if let frame = screen?.visibleFrame { panel.setFrameOrigin(NSPoint(x: frame.midX - 155, y: frame.minY + 26)) }
            panel.orderFrontRegardless()
            if state.phase == .done {
                let item = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
                dismissHUD = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: item)
            }
        } else { panel.orderOut(nil) }
    }

    private func rebuildStatusMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "Local Wispr · On this Mac", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        let record = item(state.phase == .listening ? "Finish dictation   ⌃⌥Space" : "Start dictation   ⌃⌥Space", action: #selector(toggleRecording))
        record.isEnabled = !state.phase.isActive || state.phase == .listening
        menu.addItem(record)
        let holdHint = NSMenuItem(title: "Or hold Fn to dictate · release to finish", action: nil, keyEquivalent: "")
        holdHint.isEnabled = false
        menu.addItem(holdHint)
        if state.phase.isActive && state.phase != .sending { menu.addItem(item("Cancel dictation", action: #selector(cancelRecording))) }
        if !state.output.isEmpty { menu.addItem(item("Copy last dictation", action: #selector(copyLast))) }
        menu.addItem(.separator())
        menu.addItem(item("Open Local Wispr", action: #selector(showWindow)))
        menu.addItem(item("Settings…", action: #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Local Wispr", action: #selector(quit), key: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Local Wispr")
        appMenu.addItem(item("About Local Wispr", action: #selector(about)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", action: #selector(showSettings), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide Local Wispr", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(item("Quit Local Wispr", action: #selector(quit), key: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
    func applicationWillTerminate(_ notification: Notification) { state.cancel(); state.shutdown() }
    @objc private func showWindow() { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); state.refreshPermissions() }
    @objc private func showSettings() { state.page = .settings; showWindow() }
    @objc private func toggleRecording() { state.toggle() }
    @objc private func cancelRecording() { state.cancel() }
    @objc private func copyLast() { state.copyOutput() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func about() { NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "Local Wispr", .applicationVersion: "1.3 Preview", .credits: NSAttributedString(string: "Private dictation with on-device Apple speech and local Qwen models.\nIncludes the Ollama local engine.\nBuilt for your Mac.")]) }
}

if CommandLine.arguments.contains("--runtime-self-test") {
    Task { @MainActor in
        let arguments = CommandLine.arguments
        let portIndex = arguments.firstIndex(of: "--port")
        let port = portIndex.flatMap { arguments.indices.contains($0 + 1) ? UInt16(arguments[$0 + 1]) : nil } ?? 11634
        let client = OllamaClient(port: port)
        let runtime = LocalRuntime()
        do {
            guard let resources = Bundle.main.resourceURL,
                  FileManager.default.isExecutableFile(atPath: resources.appendingPathComponent("Ollama/ollama").path) else {
                throw LocalWisprError.message("Bundled runtime is missing.")
            }
            try await runtime.ensureRunning(client: client)
            let models = try await client.models()
            let data = try JSONSerialization.data(withJSONObject: ["runtime": "bundled", "owned_runtime": runtime.ownsServer, "models": models.map(\.name), "port": Int(port)], options: .sortedKeys)
            print(String(decoding: data, as: UTF8.self))
            runtime.stop()
            exit(0)
        } catch {
            runtime.stop()
            fputs("Runtime self-test failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
    dispatchMain()
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
