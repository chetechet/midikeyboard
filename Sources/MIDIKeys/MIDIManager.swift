import CoreMIDI
import Combine
import Foundation

@MainActor
final class MIDIManager: ObservableObject {
    @Published private(set) var status = "Starting CoreMIDI..."
    @Published private(set) var activeNotes: Set<Int> = []

    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()
    private let sourceName = "MIDIKeys Virtual Keyboard" as CFString

    init() {
        createVirtualSource()
    }

    deinit {
        if source != 0 {
            MIDIEndpointDispose(source)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    func noteOn(_ note: Int, velocity: Int, channel: Int) {
        let clampedNote = UInt8(max(0, min(127, note)))
        let clampedVelocity = UInt8(max(1, min(127, velocity)))
        send(status: 0x90 | UInt8(max(0, min(15, channel - 1))), data1: clampedNote, data2: clampedVelocity)
        activeNotes.insert(Int(clampedNote))
    }

    func noteOff(_ note: Int, channel: Int) {
        let clampedNote = UInt8(max(0, min(127, note)))
        send(status: 0x80 | UInt8(max(0, min(15, channel - 1))), data1: clampedNote, data2: 0)
        activeNotes.remove(Int(clampedNote))
    }

    func allNotesOff(channel: Int) {
        for note in activeNotes {
            noteOff(note, channel: channel)
        }
        send(status: 0xB0 | UInt8(max(0, min(15, channel - 1))), data1: 123, data2: 0)
        activeNotes.removeAll()
    }

    private func createVirtualSource() {
        let clientStatus = MIDIClientCreateWithBlock("MIDIKeys MIDI Client" as CFString, &client) { [weak self] notification in
            let messageID = notification.pointee.messageID.rawValue
            Task { @MainActor in
                self?.status = "CoreMIDI notification: \(messageID)"
            }
        }

        guard clientStatus == noErr else {
            status = "Unable to create CoreMIDI client: \(clientStatus)"
            return
        }

        let sourceStatus = MIDISourceCreate(client, sourceName, &source)
        guard sourceStatus == noErr else {
            status = "Unable to create virtual MIDI source: \(sourceStatus)"
            return
        }

        status = "Broadcasting as \(sourceName as String)"
    }

    private func send(status: UInt8, data1: UInt8, data2: UInt8) {
        guard source != 0 else { return }

        var packetList = MIDIPacketList()
        withUnsafeMutablePointer(to: &packetList) { packetListPointer in
            let packet = MIDIPacketListInit(packetListPointer)
            let bytes: [UInt8] = [status, data1, data2]
            _ = bytes.withUnsafeBufferPointer { buffer in
                MIDIPacketListAdd(
                    packetListPointer,
                    MemoryLayout<MIDIPacketList>.size,
                    packet,
                    0,
                    buffer.count,
                    buffer.baseAddress!
                )
            }
            MIDIReceived(source, packetListPointer)
        }
    }
}
