import SwiftUI

@main
struct MIDIKeysApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var midi = MIDIManager()
    @StateObject private var state = AppState()
    @StateObject private var backgroundKeyboard = BackgroundKeyboardMonitor()
    @StateObject private var keyboardRouter = AppKeyboardEventRouter()

    var body: some Scene {
        Window("midikeyboard", id: "main") {
            ContentView()
                .environmentObject(midi)
                .environmentObject(state)
                .environmentObject(backgroundKeyboard)
                .frame(minWidth: 920, minHeight: 540)
                .onAppear {
                    backgroundKeyboard.configure(state: state, midi: midi)
                    keyboardRouter.configure(state: state, midi: midi)
                }
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Release All Notes") {
                    state.releaseAll(midi: midi)
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
    }
}
