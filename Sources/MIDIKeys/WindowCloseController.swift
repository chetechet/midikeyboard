import AppKit
import SwiftUI

enum AppCloseBehavior {
    static let runInBackgroundOnCloseKey = "runInBackgroundOnClose"
}

final class WindowCloseController: NSObject, NSWindowDelegate {
    static let shared = WindowCloseController()

    private weak var mainWindow: NSWindow?
    private var isTerminating = false

    func attach(to window: NSWindow) {
        if let mainWindow, mainWindow !== window {
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.orderOut(nil)
            mainWindow.makeKeyAndOrderFront(nil)
            return
        }

        guard mainWindow !== window else { return }
        mainWindow = window
        window.isReleasedWhenClosed = false
        window.delegate = self
    }

    func showMainWindow() {
        if mainWindow == nil, let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            attach(to: window)
        }
        guard let mainWindow else { return }
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func prepareForTermination() {
        isTerminating = true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !isTerminating else { return true }

        if UserDefaults.standard.bool(forKey: AppCloseBehavior.runInBackgroundOnCloseKey) {
            sender.orderOut(nil)
            return false
        }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Keep midikeyboard running in the background?"
        alert.informativeText = "Background mode keeps the menu bar app and virtual MIDI keyboard available after the window is closed."
        alert.addButton(withTitle: "Yes")
        alert.addButton(withTitle: "No")
        alert.addButton(withTitle: "Yes and Save Preference")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            sender.orderOut(nil)
            return false
        case .alertSecondButtonReturn:
            prepareForTermination()
            NSApp.terminate(nil)
            return false
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(true, forKey: AppCloseBehavior.runInBackgroundOnCloseKey)
            sender.orderOut(nil)
            return false
        default:
            return false
        }
    }
}

struct WindowCloseAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                WindowCloseController.shared.attach(to: window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                WindowCloseController.shared.attach(to: window)
            }
        }
    }
}
