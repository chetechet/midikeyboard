import Foundation

struct KeyMapping: Codable, Identifiable, Hashable {
    var id: UUID
    var key: String
    var note: Int
    var label: String

    init(id: UUID = UUID(), key: String, note: Int, label: String = "") {
        self.id = id
        self.key = key
        self.note = note
        self.label = label
    }

    var normalizedKey: String {
        key.lowercased()
    }

    var displayLabel: String {
        label.isEmpty ? noteName(note) : label
    }
}

struct KeyboardLayout: Codable, Hashable {
    var name: String
    var mappings: [KeyMapping]

    static let standard = KeyboardLayout(
        name: "FL Studio",
        mappings: [
            KeyMapping(key: "w", note: 62),
            KeyMapping(key: "s", note: 49),
            KeyMapping(key: "e", note: 64),
            KeyMapping(key: "d", note: 51),
            KeyMapping(key: "t", note: 67),
            KeyMapping(key: "g", note: 54),
            KeyMapping(key: "y", note: 69),
            KeyMapping(key: "h", note: 56),
            KeyMapping(key: "u", note: 71),
            KeyMapping(key: "j", note: 58),
            KeyMapping(key: "o", note: 74),
            KeyMapping(key: "l", note: 61),
            KeyMapping(key: "p", note: 76),
            KeyMapping(key: ";", note: 63),
            KeyMapping(key: "z", note: 48),
            KeyMapping(key: "x", note: 50),
            KeyMapping(key: "c", note: 52),
            KeyMapping(key: "v", note: 53),
            KeyMapping(key: "b", note: 55),
            KeyMapping(key: "n", note: 57),
            KeyMapping(key: "m", note: 59),
            KeyMapping(key: ",", note: 60),
            KeyMapping(key: ".", note: 62),
            KeyMapping(key: "/", note: 64),
            KeyMapping(key: "q", note: 60),
            KeyMapping(key: "r", note: 65),
            KeyMapping(key: "i", note: 72),
            KeyMapping(key: "[", note: 77),
            KeyMapping(key: "]", note: 79),
            KeyMapping(key: "\\", note: 81),
            KeyMapping(key: "2", note: 61),
            KeyMapping(key: "3", note: 63),
            KeyMapping(key: "5", note: 66),
            KeyMapping(key: "6", note: 68),
            KeyMapping(key: "7", note: 70),
            KeyMapping(key: "9", note: 73),
            KeyMapping(key: "0", note: 75),
            KeyMapping(key: "=", note: 78)
        ]
    )

    static let fallbackStandard = KeyboardLayout(
        name: "Two-row chromatic",
        mappings: [
            KeyMapping(key: "a", note: 60),
            KeyMapping(key: "w", note: 61),
            KeyMapping(key: "s", note: 62),
            KeyMapping(key: "e", note: 63),
            KeyMapping(key: "d", note: 64),
            KeyMapping(key: "f", note: 65),
            KeyMapping(key: "t", note: 66),
            KeyMapping(key: "g", note: 67),
            KeyMapping(key: "y", note: 68),
            KeyMapping(key: "h", note: 69),
            KeyMapping(key: "u", note: 70),
            KeyMapping(key: "j", note: 71),
            KeyMapping(key: "k", note: 72),
            KeyMapping(key: "o", note: 73),
            KeyMapping(key: "l", note: 74),
            KeyMapping(key: "p", note: 75),
            KeyMapping(key: ";", note: 76),
            KeyMapping(key: "'", note: 77),
            KeyMapping(key: "z", note: 48),
            KeyMapping(key: "x", note: 50),
            KeyMapping(key: "c", note: 52),
            KeyMapping(key: "v", note: 53),
            KeyMapping(key: "b", note: 55),
            KeyMapping(key: "n", note: 57),
            KeyMapping(key: "m", note: 59),
            KeyMapping(key: ",", note: 60),
            KeyMapping(key: ".", note: 62),
            KeyMapping(key: "/", note: 64)
        ]
    )
}

func noteName(_ note: Int) -> String {
    let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    let clamped = max(0, min(127, note))
    return "\(names[clamped % 12])\(clamped / 12 - 1)"
}

extension String {
    var displayKeyName: String {
        switch self {
        case " ": return "Space"
        case "\t": return "Tab"
        case "\r", "\n": return "Return"
        default: return uppercased()
        }
    }
}
