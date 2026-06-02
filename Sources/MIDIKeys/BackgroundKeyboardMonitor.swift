import AppKit
import ApplicationServices
import Combine
import Foundation

final class BackgroundKeyboardMonitor: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var status: String
    @Published private(set) var toggleShortcutLabel: String
    @Published private(set) var isRecordingShortcut = false

    private weak var state: AppState?
    private weak var midi: MIDIManager?
    private var layoutCancellable: AnyCancellable?
    private let lock = NSLock()
    private var interceptEnabled: Bool
    private var shortcutKeyCode: Int64
    private var shortcutModifiersRawValue: UInt64
    private var recordingShortcut = false
    private var shortcutRecorderMonitor: Any?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapThread: Thread?
    private var tapRunLoop: CFRunLoop?
    private var tapRunLoopKeepAliveSource: CFRunLoopSource?
    private let tapThreadReady = DispatchSemaphore(value: 0)
    private var watchdogTimer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var appActivationObservers: [NSObjectProtocol] = []
    private var consumedHotKeyKeyCode: Int64?
    private var consumedShortcutKeyCodes: Set<Int64> = []
    private var consumedBackgroundKeyCodes: Set<Int64> = []
    private var consumedMappedKeys: Set<String> = []
    private var mappedKeysSnapshot: Set<String> = []
    private var keyCodeSnapshot: [Int64: String] = [:]
    private var applicationActive = true

    private static let enabledKey = "backgroundKeyboardEnabled"
    private static let shortcutKeyCodeKey = "backgroundKeyboardShortcutKeyCode"
    private static let shortcutModifiersKey = "backgroundKeyboardShortcutModifiers"
    private static let defaultToggleKeyCode: Int64 = 40
    private static let defaultToggleModifiers: CGEventFlags = .maskCommand
    private static let hidEventTapLocation = CGEventTapLocation(rawValue: 0)!

    init() {
        let storedEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        let storedKeyCode = UserDefaults.standard.object(forKey: Self.shortcutKeyCodeKey) as? Int
        let storedModifiers = UserDefaults.standard.object(forKey: Self.shortcutModifiersKey) as? Int
        let keyCode = Int64(storedKeyCode ?? Int(Self.defaultToggleKeyCode))
        let loadedModifiers = CGEventFlags(rawValue: UInt64(storedModifiers ?? Int(Self.defaultToggleModifiers.rawValue)))
        let modifiers = Self.hasShortcutQualifier(loadedModifiers) ? loadedModifiers : Self.defaultToggleModifiers

        isEnabled = storedEnabled
        interceptEnabled = storedEnabled
        shortcutKeyCode = keyCode
        shortcutModifiersRawValue = modifiers.rawValue
        let label = Self.shortcutLabel(keyCode: keyCode, modifiers: modifiers)
        toggleShortcutLabel = label
        status = Self.statusText(enabled: storedEnabled, shortcutLabel: label)
    }

    deinit {
        stopHotKeyTap()
        if let shortcutRecorderMonitor {
            NSEvent.removeMonitor(shortcutRecorderMonitor)
        }
        appActivationObservers.forEach {
            NotificationCenter.default.removeObserver($0)
        }
    }

    @MainActor
    func configure(state: AppState, midi: MIDIManager) {
        self.state = state
        self.midi = midi
        updateMappedKeysSnapshot(layout: state.layout)
        updateKeyCodeSnapshot()
        layoutCancellable = state.$layout.sink { [weak self] layout in
            self?.updateMappedKeysSnapshot(layout: layout)
        }
        installApplicationActivationObserversIfNeeded()
        updatePermissionStatus()
        installHotKeyTapIfNeeded()
    }

    func setEnabled(_ enabled: Bool) {
        lock.lock()
        interceptEnabled = enabled
        let label = Self.shortcutLabel(
            keyCode: shortcutKeyCode,
            modifiers: CGEventFlags(rawValue: shortcutModifiersRawValue)
        )
        lock.unlock()

        DispatchQueue.main.async {
            self.isEnabled = enabled
            self.status = Self.statusText(enabled: enabled, shortcutLabel: label)
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        }

        installHotKeyTapIfNeeded()
    }

    func toggleEnabled() {
        setEnabled(!isInterceptEnabled)
    }

    func beginRecordingShortcut() {
        lock.lock()
        recordingShortcut = true
        lock.unlock()

        installShortcutRecorderIfNeeded()
        DispatchQueue.main.async {
            self.isRecordingShortcut = true
            self.status = "Press the new background toggle shortcut while midikeyboard is active."
        }
    }

    func cancelRecordingShortcut() {
        lock.lock()
        recordingShortcut = false
        let enabled = interceptEnabled
        let label = Self.shortcutLabel(
            keyCode: shortcutKeyCode,
            modifiers: CGEventFlags(rawValue: shortcutModifiersRawValue)
        )
        lock.unlock()

        DispatchQueue.main.async {
            self.isRecordingShortcut = false
            self.status = Self.statusText(enabled: enabled, shortcutLabel: label)
        }
    }

    func resetShortcutToDefault() {
        setShortcut(keyCode: Self.defaultToggleKeyCode, modifiers: Self.defaultToggleModifiers)
    }

    private var isInterceptEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return interceptEnabled
    }

    private var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return recordingShortcut
    }

    private var currentShortcut: (keyCode: Int64, modifiers: CGEventFlags) {
        lock.lock()
        defer { lock.unlock() }
        return (
            shortcutKeyCode,
            CGEventFlags(rawValue: shortcutModifiersRawValue)
        )
    }

    private func updateMappedKeysSnapshot(layout: KeyboardLayout) {
        let keys = Set(layout.mappings.map(\.normalizedKey))
        lock.lock()
        mappedKeysSnapshot = keys
        lock.unlock()
    }

    private func updateKeyCodeSnapshot() {
        let keysByCode = KeyboardLayoutDetector.currentKeyCodeMap.reduce(into: [Int64: String]()) { result, pair in
            result[Int64(pair.key)] = pair.value
        }
        lock.lock()
        keyCodeSnapshot = keysByCode
        lock.unlock()
    }

    private func installApplicationActivationObserversIfNeeded() {
        guard appActivationObservers.isEmpty else { return }
        setApplicationActive(NSApp.isActive)

        let notificationCenter = NotificationCenter.default
        appActivationObservers = [
            notificationCenter.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.setApplicationActive(true)
            },
            notificationCenter.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.setApplicationActive(false)
            }
        ]
    }

    private func setApplicationActive(_ active: Bool) {
        lock.lock()
        applicationActive = active
        lock.unlock()
    }

    private func setShortcut(keyCode: Int64, modifiers: CGEventFlags) {
        let sanitizedModifiers = Self.shortcutModifiers(from: modifiers)
        guard Self.hasShortcutQualifier(sanitizedModifiers) else {
            DispatchQueue.main.async {
                self.status = "Shortcut needs Command, Control, or Option."
            }
            return
        }
        let label = Self.shortcutLabel(keyCode: keyCode, modifiers: sanitizedModifiers)

        lock.lock()
        shortcutKeyCode = keyCode
        shortcutModifiersRawValue = sanitizedModifiers.rawValue
        recordingShortcut = false
        let enabled = interceptEnabled
        lock.unlock()

        installHotKeyTapIfNeeded()
        DispatchQueue.main.async {
            self.toggleShortcutLabel = label
            self.isRecordingShortcut = false
            self.status = Self.statusText(enabled: enabled, shortcutLabel: label)
            UserDefaults.standard.set(Int(keyCode), forKey: Self.shortcutKeyCodeKey)
            UserDefaults.standard.set(Int(sanitizedModifiers.rawValue), forKey: Self.shortcutModifiersKey)
        }
    }

    private func installShortcutRecorderIfNeeded() {
        guard shortcutRecorderMonitor == nil else { return }
        shortcutRecorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            let modifiers = Self.shortcutModifiers(from: event.modifierFlags)
            self.setShortcut(keyCode: Int64(event.keyCode), modifiers: modifiers)
            return nil
        }
    }

    private func installHotKeyTapIfNeeded() {
        startActivityIfNeeded()
        startTapThreadIfNeeded()
        updatePermissionStatus()

        guard eventTap == nil else {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return
        }

        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.tapDisabledByTimeout.rawValue)
            | (1 << CGEventType.tapDisabledByUserInput.rawValue)
        let refcon = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: Self.hidEventTapLocation,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: backgroundHotKeyEventTapCallback,
            userInfo: refcon
        ) else {
            DispatchQueue.main.async {
                self.status = "Shortcut capture needs Accessibility/Input Monitoring permission. Toggle: \(self.toggleShortcutLabel)."
            }
            requestAccessibilityIfNeeded()
            requestInputMonitoringIfNeeded()
            return
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let runLoopSource, let tapRunLoop {
            CFRunLoopAddSource(tapRunLoop, runLoopSource, .commonModes)
            CFRunLoopWakeUp(tapRunLoop)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        startWatchdogIfNeeded()
    }

    private func stopHotKeyTap() {
        watchdogTimer?.cancel()
        watchdogTimer = nil

        if let runLoopSource, let tapRunLoop {
            CFRunLoopRemoveSource(tapRunLoop, runLoopSource, .commonModes)
        }
        if let tapRunLoopKeepAliveSource, let tapRunLoop {
            CFRunLoopSourceInvalidate(tapRunLoopKeepAliveSource)
            CFRunLoopRemoveSource(tapRunLoop, tapRunLoopKeepAliveSource, .commonModes)
        }
        if let eventTap {
            CFMachPortInvalidate(eventTap)
        }
        if let tapRunLoop {
            CFRunLoopStop(tapRunLoop)
        }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        runLoopSource = nil
        eventTap = nil
        tapRunLoop = nil
        tapRunLoopKeepAliveSource = nil
        tapThread = nil
        activity = nil
    }

    private func startTapThreadIfNeeded() {
        guard tapThread == nil else { return }
        let thread = Thread { [weak self] in
            autoreleasepool {
                Thread.current.name = "MIDIKeys Global Hotkey Tap"
                let runLoop = CFRunLoopGetCurrent()
                var sourceContext = CFRunLoopSourceContext()
                guard let keepAliveSource = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &sourceContext) else {
                    self?.tapThreadReady.signal()
                    return
                }
                CFRunLoopAddSource(runLoop, keepAliveSource, .commonModes)
                self?.lock.lock()
                self?.tapRunLoop = runLoop
                self?.tapRunLoopKeepAliveSource = keepAliveSource
                self?.lock.unlock()
                self?.tapThreadReady.signal()
                CFRunLoopRun()
                CFRunLoopRemoveSource(runLoop, keepAliveSource, .commonModes)
            }
        }
        tapThread = thread
        thread.start()
        _ = tapThreadReady.wait(timeout: .now() + 1)
    }

    private func startWatchdogIfNeeded() {
        guard watchdogTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let tap = self.eventTap
            self.lock.unlock()

            guard let tap else {
                DispatchQueue.main.async {
                    self.installHotKeyTapIfNeeded()
                }
                return
            }

            if CFMachPortIsValid(tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                DispatchQueue.main.async {
                    self.runLoopSource = nil
                    self.eventTap = nil
                    self.installHotKeyTapIfNeeded()
                }
            }
        }
        watchdogTimer = timer
        timer.resume()
    }

    private func startActivityIfNeeded() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Keep midikeyboard global hotkeys active while running in the background"
        )
    }

    fileprivate func handleHotKeyTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown || type == .keyUp else {
            return Unmanaged.passUnretained(event)
        }

        if isRecording {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let normalizedModifiers = Self.shortcutModifiers(from: event.flags)
        let matchesToggleShortcut = isToggleShortcut(keyCode: keyCode, normalizedModifiers: normalizedModifiers)
        let mappedKey = mappedKeyForEvent(
            keyCode: keyCode,
            normalizedModifiers: normalizedModifiers,
            eventType: type
        )

        if type == .keyUp, shouldConsumeHotKeyUp(keyCode: keyCode, matchesToggleShortcut: matchesToggleShortcut) {
            return nil
        }

        if type == .keyUp, shouldConsumeGlobalShortcutKeyUp(keyCode: keyCode) {
            return nil
        }

        if type == .keyUp, shouldConsumeBackgroundKeyUp(keyCode: keyCode) {
            return nil
        }

        if let mappedKey {
            consumeMappedKey(mappedKey, eventType: type)
            return nil
        }

        if matchesToggleShortcut {
            if type == .keyDown {
                rememberConsumedHotKeyDown(keyCode: keyCode)
                DispatchQueue.main.async {
                    self.toggleEnabled()
                }
            }
            return nil
        }

        if shouldConsumeBackgroundKeyEvent(keyCode: keyCode, eventType: type) {
            return nil
        }

        if shouldConsumeGlobalShortcut(
            keyCode: keyCode,
            normalizedModifiers: normalizedModifiers,
            eventType: type
        ) {
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func mappedKeyForEvent(
        keyCode: Int64,
        normalizedModifiers: CGEventFlags,
        eventType: CGEventType
    ) -> String? {
        lock.lock()
        let key = keyCodeSnapshot[keyCode]
        let consumed = key.map { consumedMappedKeys.contains($0) } ?? false
        let mapped = key.map { mappedKeysSnapshot.contains($0) } ?? false
        let enabled = interceptEnabled
        let active = applicationActive
        lock.unlock()

        guard let key else {
            return nil
        }

        if eventType == .keyUp, consumed {
            return key
        }

        guard eventType == .keyDown || eventType == .keyUp else {
            return nil
        }
        guard enabled, !active, mapped else {
            return nil
        }
        return key
    }

    private func consumeMappedKey(_ key: String, eventType: CGEventType) {
        if eventType == .keyDown {
            lock.lock()
            consumedMappedKeys.insert(key)
            lock.unlock()
            Task { @MainActor in
                guard let state = self.state, let midi = self.midi else { return }
                _ = state.keyDown(key, midi: midi)
            }
            return
        }

        lock.lock()
        consumedMappedKeys.remove(key)
        lock.unlock()
        Task { @MainActor in
            guard let state = self.state, let midi = self.midi else { return }
            _ = state.keyUp(key, midi: midi)
        }
    }

    private func rememberConsumedHotKeyDown(keyCode: Int64) {
        lock.lock()
        consumedHotKeyKeyCode = keyCode
        lock.unlock()
    }

    private func shouldConsumeHotKeyUp(keyCode: Int64, matchesToggleShortcut: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if consumedHotKeyKeyCode == keyCode {
            consumedHotKeyKeyCode = nil
            return true
        }
        return matchesToggleShortcut
    }

    private func shouldConsumeBackgroundKeyEvent(keyCode: Int64, eventType: CGEventType) -> Bool {
        lock.lock()
        let enabled = interceptEnabled
        let active = applicationActive
        if enabled, !active {
            if eventType == .keyDown {
                consumedBackgroundKeyCodes.insert(keyCode)
            } else if eventType == .keyUp {
                consumedBackgroundKeyCodes.remove(keyCode)
            }
            lock.unlock()
            return true
        }
        lock.unlock()
        return false
    }

    private func shouldConsumeBackgroundKeyUp(keyCode: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return consumedBackgroundKeyCodes.remove(keyCode) != nil
    }

    private func shouldConsumeGlobalShortcut(
        keyCode: Int64,
        normalizedModifiers: CGEventFlags,
        eventType: CGEventType
    ) -> Bool {
        lock.lock()
        let enabled = interceptEnabled
        let active = applicationActive
        lock.unlock()

        guard enabled, !active, Self.hasShortcutQualifier(normalizedModifiers) else {
            return false
        }

        if eventType == .keyDown {
            lock.lock()
            consumedShortcutKeyCodes.insert(keyCode)
            lock.unlock()
            return true
        }

        if eventType == .keyUp {
            lock.lock()
            consumedShortcutKeyCodes.remove(keyCode)
            lock.unlock()
            return true
        }

        return false
    }

    private func shouldConsumeGlobalShortcutKeyUp(keyCode: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return consumedShortcutKeyCodes.remove(keyCode) != nil
    }

    private static func statusText(enabled: Bool, shortcutLabel: String) -> String {
        enabled
            ? "Background keyboard is intercepting foreground app keys and shortcuts globally. Toggle: \(shortcutLabel)."
            : "Background keyboard is off. Toggle: \(shortcutLabel)."
    }

    private static func shortcutModifiers(from flags: CGEventFlags) -> CGEventFlags {
        var modifiers: CGEventFlags = []
        if flags.contains(.maskControl) {
            modifiers.insert(.maskControl)
        }
        if flags.contains(.maskAlternate) {
            modifiers.insert(.maskAlternate)
        }
        if flags.contains(.maskCommand) {
            modifiers.insert(.maskCommand)
        }
        if flags.contains(.maskShift) {
            modifiers.insert(.maskShift)
        }
        return modifiers
    }

    private static func shortcutModifiers(from flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var modifiers: CGEventFlags = []
        if flags.contains(.control) {
            modifiers.insert(.maskControl)
        }
        if flags.contains(.option) {
            modifiers.insert(.maskAlternate)
        }
        if flags.contains(.command) {
            modifiers.insert(.maskCommand)
        }
        if flags.contains(.shift) {
            modifiers.insert(.maskShift)
        }
        return modifiers
    }

    private static func hasShortcutQualifier(_ flags: CGEventFlags) -> Bool {
        flags.contains(.maskCommand)
            || flags.contains(.maskControl)
            || flags.contains(.maskAlternate)
    }

    private func isToggleShortcut(keyCode: Int64, normalizedModifiers: CGEventFlags) -> Bool {
        let shortcut = currentShortcut
        return keyCode == shortcut.keyCode
            && normalizedModifiers.rawValue == shortcut.modifiers.rawValue
    }

    private static func shortcutLabel(keyCode: Int64, modifiers: CGEventFlags) -> String {
        var parts: [String] = []
        if modifiers.contains(.maskControl) {
            parts.append("Control")
        }
        if modifiers.contains(.maskAlternate) {
            parts.append("Option")
        }
        if modifiers.contains(.maskCommand) {
            parts.append("Command")
        }
        if modifiers.contains(.maskShift) {
            parts.append("Shift")
        }

        if let key = KeyboardLayoutDetector.key(for: UInt16(keyCode)) {
            parts.append(key.displayKeyName)
        } else {
            parts.append("Key \(keyCode)")
        }
        return parts.joined(separator: " + ")
    }

    private func requestAccessibilityIfNeeded() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func requestInputMonitoringIfNeeded() {
        _ = CGRequestListenEventAccess()
    }

    private func updatePermissionStatus() {
        let hasAccessibility = AXIsProcessTrusted()
        let hasInputMonitoring = CGPreflightListenEventAccess()

        guard hasAccessibility, hasInputMonitoring else {
            DispatchQueue.main.async {
                self.status = "Enable Accessibility and Input Monitoring permissions for midikeyboard to intercept global mapped keys and shortcuts."
            }
            if !hasAccessibility {
                requestAccessibilityIfNeeded()
            }
            if !hasInputMonitoring {
                requestInputMonitoringIfNeeded()
            }
            return
        }
    }

}

private func backgroundHotKeyEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else {
        return Unmanaged.passUnretained(event)
    }
    let monitor = Unmanaged<BackgroundKeyboardMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handleHotKeyTapEvent(type: type, event: event)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let icon = Bundle.main.imageResource(named: "MIDIKeysMenuBarIcon", extension: "png") {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = false
            item.button?.image = icon
            item.button?.imageScaling = .scaleProportionallyDown
        } else {
            item.button?.title = "midikeyboard"
        }
        if let appIcon = Bundle.main.imageResource(named: "MIDIKeysIcon", extension: "icns") {
            NSApp.applicationIconImage = appIcon
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "midikeyboard is running", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Background shortcut is configurable in midikeyboard", action: nil, keyEquivalent: ""))
        let showItem = NSMenuItem(title: "Show midikeyboard", action: #selector(showMIDIKeys), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit midikeyboard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func showMIDIKeys() {
        WindowCloseController.shared.showMainWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        WindowCloseController.shared.showMainWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        WindowCloseController.shared.prepareForTermination()
        return .terminateNow
    }
}

private extension Bundle {
    func imageResource(named name: String, extension fileExtension: String) -> NSImage? {
        guard let url = url(forResource: name, withExtension: fileExtension) else { return nil }
        return NSImage(contentsOf: url)
    }
}
