import SwiftUI

struct ComputerKeyboardMapView: View {
    @EnvironmentObject private var midi: MIDIManager
    @EnvironmentObject private var state: AppState

    let keyWidth: CGFloat
    let keyHeight: CGFloat
    let keySpacing: CGFloat
    let rowSpacing: CGFloat
    let offsetScale: CGFloat

    init(
        keyWidth: CGFloat = 44,
        keyHeight: CGFloat = 42,
        keySpacing: CGFloat = 6,
        rowSpacing: CGFloat = 8,
        offsetScale: CGFloat = 1
    ) {
        self.keyWidth = keyWidth
        self.keyHeight = keyHeight
        self.keySpacing = keySpacing
        self.rowSpacing = rowSpacing
        self.offsetScale = offsetScale
    }

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(state.keyboardRows) { row in
                HStack(spacing: keySpacing) {
                    Color.clear
                        .frame(width: row.leadingOffset * offsetScale, height: 1)
                    ForEach(row.keys.indices, id: \.self) { index in
                        let key = row.keys[index]
                        Button {
                            state.beginRemapping(key: key)
                        } label: {
                            KeyboardKeyCap(
                                key: key,
                                note: state.note(for: key),
                                activeNotes: midi.activeNotes,
                                isSelectedForRemap: state.selectedRemapKey == key.lowercased(),
                                keyWidth: keyWidth,
                                keyHeight: keyHeight
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click to choose this key, then click a piano note to remap it or Unassign to remove it.")
                    }
                }
            }
        }
    }
}

private struct KeyboardKeyCap: View {
    let key: String
    let note: Int?
    let activeNotes: Set<Int>
    let isSelectedForRemap: Bool
    let keyWidth: CGFloat
    let keyHeight: CGFloat

    private var isActive: Bool {
        note.map { activeNotes.contains($0) } ?? false
    }

    private var backgroundColor: Color {
        if isSelectedForRemap { return .orange.opacity(0.28) }
        if isActive { return .accentColor }
        return note == nil ? Color.secondary.opacity(0.08) : Color.secondary.opacity(0.16)
    }

    private var strokeColor: Color {
        if isSelectedForRemap { return .orange }
        return note == nil ? Color.secondary.opacity(0.14) : Color.accentColor.opacity(0.35)
    }

    var body: some View {
        VStack(spacing: max(1, keyHeight * 0.07)) {
            Text(key.displayKeyName)
                .font(.system(size: max(9, keyHeight * 0.36), design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(note.map(noteName) ?? "")
                .font(.system(size: max(7, keyHeight * 0.24)))
                .foregroundStyle(isActive ? .white.opacity(0.9) : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: keyWidth, height: keyHeight)
        .background(backgroundColor)
        .foregroundStyle(isActive ? .white : .primary)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(strokeColor, lineWidth: isSelectedForRemap ? 2 : 1)
        )
    }
}
