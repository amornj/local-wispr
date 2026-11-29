import AppKit
import ApplicationServices
import Carbon

final class GlobalShortcut {
    var onPress: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var available = false

    func register() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { shortcut.onPress?() }
            return noErr
        }, 1, &type, context, &handler)
        guard status == noErr else { return }
        let id = EventHotKeyID(signature: 0x4C575350, id: 1)
        available = RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

final class FnHoldShortcut {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onGlobalPress: (() -> Void)?
    var onAvailabilityChange: ((Bool) -> Void)?
    var onPermissionChange: ((Bool, Bool) -> Void)?
    private var localMonitor: Any?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var trusted: Bool?
    private var listeningAllowed: Bool?
    private var nextAttempt = Date.distantPast
    private var keyState = FnKeyState()
    private(set) var available = false {
        didSet { if oldValue != available { onAvailabilityChange?(available) } }
    }

    func register() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
            return event
        }
        refresh(force: true)
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.release() })
        }
    }

    func reconnect() { refresh(force: true) }

    private func refresh(force: Bool = false) {
        let accessibility = AXIsProcessTrusted()
        let inputMonitoring = CGPreflightListenEventAccess()
        if force || trusted != accessibility || listeningAllowed != inputMonitoring {
            removeTap()
            trusted = accessibility
            listeningAllowed = inputMonitoring
            nextAttempt = .distantPast
            onPermissionChange?(accessibility, inputMonitoring)
        }
        // A passive event tap supports Input Monitoring independently of AX.
        // Do not block a granted keyboard-listening permission on AX trust.
        guard accessibility || inputMonitoring else { available = false; return }
        if let tap, CFMachPortIsValid(tap) {
            if !CGEvent.tapIsEnabled(tap: tap) { release(); CGEvent.tapEnable(tap: tap, enable: true) }
            available = CGEvent.tapIsEnabled(tap: tap)
            return
        }
        guard Date() >= nextAttempt else { return }
        removeTap()
        nextAttempt = Date().addingTimeInterval(2)
        let mask = CGEventMask(1) << CGEventType.flagsChanged.rawValue
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let listener = Unmanaged<FnHoldShortcut>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                listener.release()
                if let tap = listener.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if type == .flagsChanged {
                listener.handleKey(keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)), functionIsDown: event.flags.contains(.maskSecondaryFn), fromGlobalTap: true)
            }
            // Observe Fn only; never suppress keyboard events or log typed keys.
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { available = false; return }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap); available = false; return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        available = CGEvent.tapIsEnabled(tap: tap)
    }

    // Tests pass event objects directly; no events are posted to the system.
    func handle(_ event: NSEvent) {
        guard event.type == .flagsChanged else { return }
        handleKey(keyCode: event.keyCode, functionIsDown: event.modifierFlags.contains(.function), fromGlobalTap: false)
    }

    private func handleKey(keyCode: UInt16, functionIsDown: Bool, fromGlobalTap: Bool) {
        guard let edge = keyState.update(keyCode: keyCode, functionIsDown: functionIsDown) else { return }
        DispatchQueue.main.async { [weak self] in
            if edge == .pressed {
                if fromGlobalTap, let front = NSWorkspace.shared.frontmostApplication,
                   front.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.onGlobalPress?() }
                self?.onPress?()
            } else { self?.onRelease?() }
        }
    }

    private func release() {
        if keyState.release() != nil { DispatchQueue.main.async { [weak self] in self?.onRelease?() } }
    }
    private func removeTap() {
        release()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil; tap = nil; available = false
    }
    deinit {
        permissionTimer?.invalidate()
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}

@MainActor enum TextInsertion {
    static var hasAccessibility: Bool { AXIsProcessTrusted() }
    static var hasPasteAccess: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }
    static var hasInputMonitoring: Bool { CGPreflightListenEventAccess() }

    static func requestInputMonitoring() {
        _ = CGRequestListenEventAccess()
        openPrivacy("Privacy_ListenEvent")
    }

    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacy("Privacy_Accessibility")
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // Keep rich clipboard contents unless the user changes the clipboard while we paste.
    static func paste(_ text: String, into target: NSRunningApplication?, copyOnly: Bool) async -> String {
        guard !copyOnly, let target, !target.isTerminated, target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            copy(text)
            return "Copied to clipboard"
        }
        guard hasPasteAccess else {
            copy(text)
            return "Copied — enable Accessibility for automatic paste"
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            copy(text)
            return "Copied — paste with ⌘V"
        }
        // Never paste into an app the user switched to while cleanup was running.
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.processIdentifier == target.processIdentifier || front?.processIdentifier == ProcessInfo.processInfo.processIdentifier else {
            copy(text)
            return "Copied — focus changed, paste with ⌘V"
        }
        let previous = NSPasteboard.general.pasteboardItems?.map { item in
            item.types.compactMap { type -> (NSPasteboard.PasteboardType, Data)? in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        } ?? []
        target.activate(options: [])
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else {
            copy(text)
            return "Copied — paste with ⌘V"
        }
        copy(text)
        let pasteChange = NSPasteboard.general.changeCount
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        try? await Task.sleep(nanoseconds: 550_000_000)
        if NSPasteboard.general.changeCount == pasteChange {
            let items = previous.map { values -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            NSPasteboard.general.clearContents()
            if !items.isEmpty { NSPasteboard.general.writeObjects(items) }
        }
        return "Sent to \(target.localizedName ?? "your app") · Copy is available below"
    }

    static func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
}
