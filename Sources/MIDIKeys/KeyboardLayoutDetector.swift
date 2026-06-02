import Carbon
import Foundation

struct PhysicalKeyboardRow: Identifiable, Hashable {
    let id: String
    let keys: [String]
    let leadingOffset: Double
}

enum KeyboardLayoutDetector {
    private static let fallbackRows = [
        PhysicalKeyboardRow(id: "number", keys: "`1234567890-=".map(String.init), leadingOffset: 0),
        PhysicalKeyboardRow(id: "top", keys: "qwertyuiop[]\\".map(String.init), leadingOffset: 24),
        PhysicalKeyboardRow(id: "home", keys: "asdfghjkl;'".map(String.init), leadingOffset: 38),
        PhysicalKeyboardRow(id: "bottom", keys: "zxcvbnm,./".map(String.init), leadingOffset: 62)
    ]

    private static let physicalKeyCodes: [[UInt16]] = [
        [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24],
        [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
        [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39],
        [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
    ]

    private static let rowIDs = ["number", "top", "home", "bottom"]
    private static let rowOffsets = [0.0, 24.0, 38.0, 62.0]

    static var currentRows: [PhysicalKeyboardRow] {
        guard let keyboardLayout = currentKeyboardLayoutData() else {
            return fallbackRows
        }

        let rows = physicalKeyCodes.enumerated().map { rowIndex, keyCodes in
            PhysicalKeyboardRow(
                id: rowIDs[rowIndex],
                keys: keyCodes.enumerated().map { keyIndex, keyCode in
                    translatedKey(for: keyCode, keyboardLayout: keyboardLayout) ?? fallbackRows[rowIndex].keys[keyIndex]
                },
                leadingOffset: rowOffsets[rowIndex]
            )
        }

        return rows.contains { $0.keys.contains(where: { !$0.isEmpty }) } ? rows : fallbackRows
    }

    static func key(for keyCode: UInt16) -> String? {
        guard let keyboardLayout = currentKeyboardLayoutData() else {
            return fallbackKey(for: keyCode)
        }
        return translatedKey(for: keyCode, keyboardLayout: keyboardLayout) ?? fallbackKey(for: keyCode)
    }

    static var currentKeyCodeMap: [UInt16: String] {
        let rows = currentRows
        var map: [UInt16: String] = [:]
        for (rowIndex, keyCodes) in physicalKeyCodes.enumerated() {
            guard rows.indices.contains(rowIndex) else { continue }
            for (keyIndex, keyCode) in keyCodes.enumerated() {
                guard rows[rowIndex].keys.indices.contains(keyIndex) else { continue }
                let key = rows[rowIndex].keys[keyIndex].lowercased()
                if !key.isEmpty {
                    map[keyCode] = key
                }
            }
        }
        return map
    }

    static var defaultLayout: KeyboardLayout {
        let rows = currentRows
        let keysByRow = rows.map(\.keys)
        let mappings: [KeyMapping] = [
            mapping(keysByRow, row: 2, index: 0, note: 60),
            mapping(keysByRow, row: 1, index: 1, note: 61),
            mapping(keysByRow, row: 2, index: 1, note: 62),
            mapping(keysByRow, row: 1, index: 2, note: 63),
            mapping(keysByRow, row: 2, index: 2, note: 64),
            mapping(keysByRow, row: 2, index: 3, note: 65),
            mapping(keysByRow, row: 1, index: 4, note: 66),
            mapping(keysByRow, row: 2, index: 4, note: 67),
            mapping(keysByRow, row: 1, index: 5, note: 68),
            mapping(keysByRow, row: 2, index: 5, note: 69),
            mapping(keysByRow, row: 1, index: 6, note: 70),
            mapping(keysByRow, row: 2, index: 6, note: 71),
            mapping(keysByRow, row: 2, index: 7, note: 72),
            mapping(keysByRow, row: 1, index: 8, note: 73),
            mapping(keysByRow, row: 2, index: 8, note: 74),
            mapping(keysByRow, row: 1, index: 9, note: 75),
            mapping(keysByRow, row: 2, index: 9, note: 76),
            mapping(keysByRow, row: 2, index: 10, note: 77),
            mapping(keysByRow, row: 3, index: 0, note: 48),
            mapping(keysByRow, row: 3, index: 1, note: 50),
            mapping(keysByRow, row: 3, index: 2, note: 52),
            mapping(keysByRow, row: 3, index: 3, note: 53),
            mapping(keysByRow, row: 3, index: 4, note: 55),
            mapping(keysByRow, row: 3, index: 5, note: 57),
            mapping(keysByRow, row: 3, index: 6, note: 59),
            mapping(keysByRow, row: 3, index: 7, note: 60),
            mapping(keysByRow, row: 3, index: 8, note: 62),
            mapping(keysByRow, row: 3, index: 9, note: 64)
        ].compactMap { $0 }

        return KeyboardLayout(name: "Detected keyboard default", mappings: mappings)
    }

    private static func mapping(_ rows: [[String]], row: Int, index: Int, note: Int) -> KeyMapping? {
        guard rows.indices.contains(row), rows[row].indices.contains(index) else { return nil }
        let key = rows[row][index].lowercased()
        guard !key.isEmpty else { return nil }
        return KeyMapping(key: key, note: note)
    }

    private static func currentKeyboardLayoutData() -> UnsafePointer<UCKeyboardLayout>? {
        guard
            let inputSource = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let data = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData)
        else {
            return nil
        }

        let keyboardLayoutData = Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
        return unsafeBitCast(CFDataGetBytePtr(keyboardLayoutData), to: UnsafePointer<UCKeyboardLayout>.self)
    }

    private static func fallbackKey(for keyCode: UInt16) -> String? {
        for (rowIndex, keyCodes) in physicalKeyCodes.enumerated() {
            if let keyIndex = keyCodes.firstIndex(of: keyCode) {
                return fallbackRows[rowIndex].keys[keyIndex]
            }
        }
        return nil
    }

    private static func translatedKey(for keyCode: UInt16, keyboardLayout: UnsafePointer<UCKeyboardLayout>) -> String? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)

        let status = UCKeyTranslate(
            keyboardLayout,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &length,
            &chars
        )

        guard status == noErr, length > 0 else { return nil }
        let value = String(utf16CodeUnits: chars, count: length).lowercased()
        return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : String(value.prefix(1))
    }
}
