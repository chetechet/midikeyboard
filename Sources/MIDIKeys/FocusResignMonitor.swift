import AppKit
import SwiftUI

struct FocusResignMonitor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.attach(to: nsView)
    }

    final class Coordinator {
        private weak var view: NSView?
        private var monitor: Any?

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.resignTextFocusIfNeeded(for: event)
                return event
            }
        }

        private func resignTextFocusIfNeeded(for event: NSEvent) {
            guard
                let window = view?.window,
                event.window === window,
                let contentView = window.contentView
            else {
                return
            }

            let point = contentView.convert(event.locationInWindow, from: nil)
            guard let clickedView = contentView.hitTest(point), !clickedView.isTextInputOrEditor else {
                return
            }

            if window.firstResponder is NSTextView {
                window.makeFirstResponder(nil)
            }
        }
    }
}

private extension NSView {
    var isTextInputOrEditor: Bool {
        var current: NSView? = self
        while let view = current {
            if view is NSTextView {
                return true
            }
            if let textField = view as? NSTextField, textField.isEditable {
                return true
            }
            current = view.superview
        }
        return false
    }
}
