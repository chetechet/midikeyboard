import SwiftUI

struct PianoKeyboardView: View {
    @EnvironmentObject private var midi: MIDIManager
    @EnvironmentObject private var state: AppState

    let noteRange: ClosedRange<Int>

    private var whiteNotes: [Int] {
        noteRange.filter { !$0.isBlackPianoKey }
    }

    private var blackNotes: [Int] {
        noteRange.filter(\.isBlackPianoKey)
    }

    var body: some View {
        GeometryReader { geometry in
            let whiteWidth = geometry.size.width / CGFloat(max(1, whiteNotes.count))

            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(whiteNotes, id: \.self) { note in
                        PianoKeyView(note: note, isBlack: false)
                            .frame(width: whiteWidth)
                    }
                }

                ForEach(blackNotes, id: \.self) { note in
                    PianoKeyView(note: note, isBlack: true)
                        .frame(width: whiteWidth * 0.62, height: geometry.size.height * 0.62)
                        .offset(x: blackKeyXOffset(note: note, whiteWidth: whiteWidth))
                }
            }
        }
    }

    private func blackKeyXOffset(note: Int, whiteWidth: CGFloat) -> CGFloat {
        let index = whiteNotes.prefix { $0 < note }.count
        return CGFloat(index) * whiteWidth - whiteWidth * 0.31
    }
}

private struct PianoKeyView: View {
    @EnvironmentObject private var midi: MIDIManager
    @EnvironmentObject private var state: AppState

    let note: Int
    let isBlack: Bool

    private var shiftedNote: Int {
        max(0, min(127, note + state.octaveShift * 12))
    }

    private var isActive: Bool {
        midi.activeNotes.contains(shiftedNote)
    }

    private var fillColor: Color {
        if isActive { return .accentColor }
        return isBlack ? .black : .white
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: isBlack ? 4 : 5)
                .fill(fillColor)
                .shadow(color: .black.opacity(isBlack ? 0.22 : 0.08), radius: isBlack ? 4 : 1, x: 0, y: 1)
            Text(noteName(shiftedNote))
                .font(.caption2)
                .foregroundStyle(isBlack ? .white.opacity(0.82) : .secondary)
                .padding(.bottom, 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: isBlack ? 4 : 5)
                .stroke(isBlack ? Color.black.opacity(0.6) : Color.secondary.opacity(0.35))
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in state.mouseNoteDown(note, midi: midi) }
                .onEnded { _ in state.mouseNoteUp(note, midi: midi) }
        )
    }
}
