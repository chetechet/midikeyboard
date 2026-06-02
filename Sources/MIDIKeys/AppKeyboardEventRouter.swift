import AppKit
import Foundation

@MainActor
final class AppKeyboardEventRouter: ObservableObject {
    private weak var state: AppState?
    private weak var midi: MIDIManager?
    private var monitor: Any?

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func configure(state: AppState, midi: MIDIManager) {
        self.state = state
        self.midi = midi
        installIfNeeded()
        clearInitialTextFocus()
    }

    private func installIfNeeded() {
        guard monitor == nil else { return }

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, NSApp.isActive else { return event }

            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let shouldConsume = MainActor.assumeIsolated {
                self.handleKeyEvent(
                    key: key,
                    isKeyDown: event.type == .keyDown,
                    isKeyUp: event.type == .keyUp,
                    isRepeat: event.isARepeat,
                    isEditingText: NSApp.keyWindow?.isEditingText == true,
                    hasReservedModifiers: event.modifierFlags.intersection([.command, .control, .option]).isEmpty == false
                )
            }

            return shouldConsume ? nil : event
        }
    }

    private func handleKeyEvent(
        key: String,
        isKeyDown: Bool,
        isKeyUp: Bool,
        isRepeat: Bool,
        isEditingText: Bool,
        hasReservedModifiers: Bool
    ) -> Bool {
        guard let state, let midi else { return false }
        guard !isEditingText, !hasReservedModifiers, !key.isEmpty, key != "\u{1B}" else {
            return false
        }

        if isKeyDown {
            if !isRepeat {
                _ = state.keyDown(key, midi: midi)
            }
            return true
        }

        if isKeyUp {
            _ = state.keyUp(key, midi: midi)
            return true
        }

        return false
    }

    private func clearInitialTextFocus() {
        DispatchQueue.main.async {
            guard NSApp.keyWindow?.firstResponder is NSTextView else { return }
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }
}

private extension NSWindow {
    var isEditingText: Bool {
        firstResponder is NSTextView
    }
}
