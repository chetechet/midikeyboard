import Foundation

struct KeyboardLayoutPresetFile: Codable {
    var version: Int
    var exportedAt: Date
    var layout: KeyboardLayout

    init(layout: KeyboardLayout) {
        version = 1
        exportedAt = Date()
        self.layout = layout
    }
}

struct SavedPreset: Identifiable, Hashable {
    let id: URL
    let name: String
    let url: URL
}
