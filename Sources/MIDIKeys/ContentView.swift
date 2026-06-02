import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var midi: MIDIManager
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var backgroundKeyboard: BackgroundKeyboardMonitor
    @AppStorage(AppCloseBehavior.runInBackgroundOnCloseKey) private var runInBackgroundOnClose = false

    @State private var showingLayoutJSON = false
    @State private var layoutJSON = ""
    @State private var importError: String?

    var body: some View {
        HSplitView {
            controlPanel
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 380)

            playSurface
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            FocusResignMonitor()
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
        .background(WindowCloseAccessor())
        .sheet(isPresented: $showingLayoutJSON) {
            layoutJSONSheet
        }
    }

    private var controlPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("midikeyboard")
                    .font(.largeTitle.weight(.semibold))
                Text(midi.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Velocity")
                    Spacer()
                    Text("\(Int(state.velocity))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $state.velocity, in: 1...127, step: 1)

                Stepper(value: $state.channel, in: 1...16) {
                    HStack {
                        Text("MIDI channel")
                        Spacer()
                        Text("\(state.channel)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Stepper(value: $state.octaveShift, in: -4...4) {
                    HStack {
                        Text("Octave shift")
                        Spacer()
                        Text(state.octaveShift.signedDisplay)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { backgroundKeyboard.isEnabled },
                    set: { backgroundKeyboard.setEnabled($0) }
                )) {
                    Label("Background keyboard", systemImage: "keyboard")
                }
                Toggle(isOn: $runInBackgroundOnClose) {
                    Label("Run on close", systemImage: "macwindow.on.rectangle")
                }
                Text(backgroundKeyboard.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text("Shortcut: \(backgroundKeyboard.toggleShortcutLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button {
                        backgroundKeyboard.beginRecordingShortcut()
                    } label: {
                        Label(
                            backgroundKeyboard.isRecordingShortcut ? "Press Shortcut" : "Customize",
                            systemImage: "record.circle"
                        )
                    }
                    .disabled(backgroundKeyboard.isRecordingShortcut)

                    if backgroundKeyboard.isRecordingShortcut {
                        Button("Cancel") {
                            backgroundKeyboard.cancelRecordingShortcut()
                        }
                    }

                    Button {
                        backgroundKeyboard.resetShortcutToDefault()
                    } label: {
                        Label("Default", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(backgroundKeyboard.isRecordingShortcut)
                }
                .controlSize(.small)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Presets")
                    .font(.headline)

                TextField("Preset name", text: $state.presetName)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button {
                        state.savePreset()
                    } label: {
                        Label("Save", systemImage: "square.and.arrow.down")
                    }

                    Menu {
                        if state.savedPresets.isEmpty {
                            Text("No presets saved")
                        } else {
                            ForEach(state.savedPresets) { preset in
                                Button(preset.name) {
                                    state.loadPreset(preset)
                                }
                            }
                        }
                    } label: {
                        Label("Load", systemImage: "folder")
                    }

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(state.presetsDirectory.path, forType: .string)
                    } label: {
                        Label("Path", systemImage: "link")
                    }

                    Button {
                        state.resetLayout()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                    }
                }

                Text(state.presetsDirectory.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if !state.presetStatus.isEmpty {
                    Text(state.presetStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(role: .destructive) {
                state.releaseAll(midi: midi)
            } label: {
                Label("Release All Notes", systemImage: "stop.circle")
                    .frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.escape, modifiers: [])
            .controlSize(.large)
        }
            .padding(20)
        }
    }

    private var playSurface: some View {
        GeometryReader { geometry in
            let innerWidth = max(1, geometry.size.width - 48)
            let innerHeight = max(1, geometry.size.height - 30)
            let keyboardBaseWidth: CGFloat = 668
            let keyboardScale = min(1, innerWidth / keyboardBaseWidth)
            let keyWidth = 44 * keyboardScale
            let keyHeight = 42 * keyboardScale
            let keySpacing = 6 * keyboardScale
            let rowSpacing = 8 * keyboardScale
            let keyboardHeight = keyHeight * 4 + rowSpacing * 3
            let remapHeight: CGFloat = state.selectedRemapKey == nil ? 0 : 48
            let verticalChrome = 22 + 12 + remapHeight + (remapHeight == 0 ? 0 : 12) + keyboardHeight + 12
            let pianoHeight = max(120, min(520, innerHeight - verticalChrome))

            VStack(alignment: .leading, spacing: 12) {
                Text(playSurfaceHint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 150)

                if let selectedKey = state.selectedRemapKey {
                    HStack(spacing: 10) {
                        Label("Mapping \(selectedKey.displayKeyName)", systemImage: "cursorarrow.rays")
                            .font(.callout.weight(.semibold))
                        Text("Click a piano note to assign it, or unassign it.")
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            state.unassignSelectedKey()
                        } label: {
                            Label("Unassign", systemImage: "xmark.circle")
                        }
                        .controlSize(.small)
                        Button("Cancel") {
                            state.cancelRemapping()
                        }
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                ComputerKeyboardMapView(
                    keyWidth: keyWidth,
                    keyHeight: keyHeight,
                    keySpacing: keySpacing,
                    rowSpacing: rowSpacing,
                    offsetScale: keyboardScale
                )
                    .environmentObject(state)
                    .environmentObject(midi)

                PianoKeyboardView(noteRange: 48...84)
                    .frame(height: pianoHeight)
                    .environmentObject(state)
                    .environmentObject(midi)
            }
            .padding(.top, 14)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay(alignment: .topTrailing) {
                activeNoteReadout
                    .padding(.top, 14)
                    .padding(.trailing, 24)
            }
        }
    }

    private var playSurfaceHint: String {
        if state.selectedRemapKey != nil {
            return "Click a piano note to finish remapping, or use Unassign to remove this key."
        }
        if backgroundKeyboard.isEnabled {
            return "Play mapped keys from this app or in the background. Click a key square to remap it."
        }
        return "Click this area to play mapped keys. Click a key square to remap it."
    }

    private var activeNoteReadout: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(midi.activeNotes.isEmpty ? Color.secondary.opacity(0.35) : Color.green)
                .frame(width: 10, height: 10)
            Text(midi.activeNotes.sorted().map(noteName).joined(separator: " "))
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 130, alignment: .trailing)
        }
    }

    private var layoutJSONSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Layout JSON")
                .font(.title2.weight(.semibold))

            TextEditor(text: $layoutJSON)
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 620, minHeight: 420)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.25))
                )

            if let importError {
                Text(importError)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Paste") {
                    layoutJSON = NSPasteboard.general.string(forType: .string) ?? layoutJSON
                }
                Spacer()
                Button("Cancel") {
                    showingLayoutJSON = false
                }
                Button("Import") {
                    do {
                        try state.importLayout(from: layoutJSON)
                        showingLayoutJSON = false
                    } catch {
                        importError = "Import failed: \(error.localizedDescription)"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}
