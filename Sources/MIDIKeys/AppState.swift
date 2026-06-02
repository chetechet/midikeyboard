import Combine
import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var layout: KeyboardLayout {
        didSet { persist() }
    }
    @Published var velocity: Double {
        didSet { UserDefaults.standard.set(velocity, forKey: Self.velocityKey) }
    }
    @Published var channel: Int {
        didSet { UserDefaults.standard.set(channel, forKey: Self.channelKey) }
    }
    @Published var octaveShift: Int {
        didSet { UserDefaults.standard.set(octaveShift, forKey: Self.octaveShiftKey) }
    }
    @Published var selectedRemapKey: String?
    @Published var keyboardRows = KeyboardLayoutDetector.currentRows
    @Published var presetName = ""
    @Published var savedPresets: [SavedPreset] = []
    @Published var presetStatus = ""

    private var pressedKeys: [String: Int] = [:]
    private var mouseHeldNotes: Set<Int> = []

    private static let layoutKey = "savedKeyboardLayout"
    private static let velocityKey = "velocity"
    private static let channelKey = "channel"
    private static let octaveShiftKey = "octaveShift"
    private static let detectedDefaultVersionKey = "detectedDefaultVersion"
    private static let detectedDefaultVersion = 3

    init() {
        let detectedDefault = KeyboardLayout.standard
        let storedDetectedDefaultVersion = UserDefaults.standard.integer(forKey: Self.detectedDefaultVersionKey)
        if storedDetectedDefaultVersion < Self.detectedDefaultVersion {
            layout = detectedDefault
            UserDefaults.standard.set(Self.detectedDefaultVersion, forKey: Self.detectedDefaultVersionKey)
        } else if let data = UserDefaults.standard.data(forKey: Self.layoutKey),
                  let decoded = try? JSONDecoder().decode(KeyboardLayout.self, from: data) {
            layout = decoded
        } else {
            layout = detectedDefault
            UserDefaults.standard.set(Self.detectedDefaultVersion, forKey: Self.detectedDefaultVersionKey)
        }

        let storedVelocity = UserDefaults.standard.double(forKey: Self.velocityKey)
        velocity = storedVelocity == 0 ? 96 : storedVelocity

        let storedChannel = UserDefaults.standard.integer(forKey: Self.channelKey)
        channel = storedChannel == 0 ? 1 : storedChannel

        octaveShift = UserDefaults.standard.integer(forKey: Self.octaveShiftKey)

        refreshPresets()
        persist()
    }

    var sortedMappings: [KeyMapping] {
        layout.mappings.sorted {
            if $0.note == $1.note {
                return $0.key < $1.key
            }
            return $0.note < $1.note
        }
    }

    func note(for key: String) -> Int? {
        let normalized = key.lowercased()
        guard let mapping = layout.mappings.first(where: { $0.normalizedKey == normalized }) else {
            return nil
        }
        return transposed(mapping.note)
    }

    func beginRemapping(key: String) {
        selectedRemapKey = key.lowercased()
    }

    func cancelRemapping() {
        selectedRemapKey = nil
    }

    func assignSelectedKey(toPianoNote note: Int) {
        guard let key = selectedRemapKey else { return }
        setMapping(key: key, note: note)
        selectedRemapKey = nil
    }

    func unassignSelectedKey() {
        guard let key = selectedRemapKey else { return }
        unassignKey(key)
        selectedRemapKey = nil
    }

    func setMapping(key: String, note: Int) {
        let normalized = String(key.lowercased().prefix(1))
        let clampedNote = max(0, min(127, note))
        if let index = layout.mappings.firstIndex(where: { $0.normalizedKey == normalized }) {
            layout.mappings[index].note = clampedNote
        } else {
            layout.mappings.append(KeyMapping(key: normalized, note: clampedNote))
        }
    }

    func unassignKey(_ key: String) {
        let normalized = String(key.lowercased().prefix(1))
        layout.mappings.removeAll { $0.normalizedKey == normalized }
    }

    @discardableResult
    func keyDown(_ key: String, midi: MIDIManager) -> Bool {
        let normalized = key.lowercased()
        guard pressedKeys[normalized] == nil, let note = note(for: normalized) else {
            return false
        }
        pressedKeys[normalized] = note
        midi.noteOn(note, velocity: Int(velocity.rounded()), channel: channel)
        return true
    }

    @discardableResult
    func keyUp(_ key: String, midi: MIDIManager) -> Bool {
        let normalized = key.lowercased()
        guard let note = pressedKeys.removeValue(forKey: normalized) else {
            return false
        }
        midi.noteOff(note, channel: channel)
        return true
    }

    func mouseNoteDown(_ note: Int, midi: MIDIManager) {
        if selectedRemapKey != nil {
            assignSelectedKey(toPianoNote: note)
            return
        }

        let shifted = transposed(note)
        guard !mouseHeldNotes.contains(shifted) else { return }
        mouseHeldNotes.insert(shifted)
        midi.noteOn(shifted, velocity: Int(velocity.rounded()), channel: channel)
    }

    func mouseNoteUp(_ note: Int, midi: MIDIManager) {
        let shifted = transposed(note)
        guard mouseHeldNotes.remove(shifted) != nil else { return }
        midi.noteOff(shifted, channel: channel)
    }

    func releaseAll(midi: MIDIManager) {
        pressedKeys.removeAll()
        mouseHeldNotes.removeAll()
        midi.allNotesOff(channel: channel)
    }

    func addMapping() {
        let usedKeys = Set(layout.mappings.map(\.normalizedKey))
        let fallbackKey = "qwertyuiopasdfghjklzxcvbnm".map(String.init).first { !usedKeys.contains($0) } ?? " "
        let nextNote = min(127, (layout.mappings.map(\.note).max() ?? 59) + 1)
        layout.mappings.append(KeyMapping(key: fallbackKey, note: nextNote))
    }

    func deleteMappings(at offsets: IndexSet) {
        let idsToDelete = offsets.map { sortedMappings[$0].id }
        layout.mappings.removeAll { idsToDelete.contains($0.id) }
    }

    func resetLayout() {
        keyboardRows = KeyboardLayoutDetector.currentRows
        layout = .standard
    }

    func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            presetStatus = "Enter a preset name first."
            return
        }

        do {
            try FileManager.default.createDirectory(at: presetsDirectory, withIntermediateDirectories: true)
            let url = presetsDirectory.appendingPathComponent(Self.safePresetFilename(name))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(KeyboardLayoutPresetFile(layout: layout))
            try data.write(to: url, options: .atomic)
            presetStatus = "Saved \(url.lastPathComponent)"
            refreshPresets()
        } catch {
            presetStatus = "Save failed: \(error.localizedDescription)"
        }
    }

    func loadPreset(_ preset: SavedPreset) {
        do {
            let data = try Data(contentsOf: preset.url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let presetFile = try? decoder.decode(KeyboardLayoutPresetFile.self, from: data) {
                layout = presetFile.layout
            } else {
                layout = try decoder.decode(KeyboardLayout.self, from: data)
            }
            presetName = preset.name
            presetStatus = "Loaded \(preset.url.lastPathComponent)"
        } catch {
            presetStatus = "Load failed: \(error.localizedDescription)"
        }
    }

    func refreshPresets() {
        do {
            try FileManager.default.createDirectory(at: presetsDirectory, withIntermediateDirectories: true)
            let urls = try FileManager.default.contentsOfDirectory(
                at: presetsDirectory,
                includingPropertiesForKeys: nil
            )
            savedPresets = urls
                .filter { $0.pathExtension.lowercased() == "json" }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map { SavedPreset(id: $0, name: Self.displayName(forPresetURL: $0), url: $0) }
        } catch {
            savedPresets = []
            presetStatus = "Preset scan failed: \(error.localizedDescription)"
        }
    }

    var presetsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("midikeyboard Presets", isDirectory: true)
    }

    func importLayout(from json: String) throws {
        let data = Data(json.utf8)
        layout = try JSONDecoder().decode(KeyboardLayout.self, from: data)
    }

    func exportLayout() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(layout) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private func transposed(_ note: Int) -> Int {
        max(0, min(127, note + octaveShift * 12))
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        UserDefaults.standard.set(data, forKey: Self.layoutKey)
    }

    private static func safePresetFilename(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_()[]"))
        let scalars = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? "Untitled" : cleaned).midikeys.json"
    }

    private static func displayName(forPresetURL url: URL) -> String {
        url.deletingPathExtension().deletingPathExtension().lastPathComponent
    }
}
