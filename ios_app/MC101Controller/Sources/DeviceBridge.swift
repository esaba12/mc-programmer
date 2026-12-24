import Foundation
import MCProgrammer

/// Owns the MC-101 MIDI connection and exposes device state to the UI.
///
/// Wraps MCProgrammer's `CoreMIDITransport` + `MCClient`. All blocking RQ1 reads run on a
/// private serial queue so a UI never blocks the main thread and two transfers don't race.
/// Scene/clip launches go through the library's already-non-blocking Program Change path.
enum BridgeError: LocalizedError {
    case noDeviceFound
    case notConnected

    var errorDescription: String? {
        switch self {
        case .noDeviceFound: return "No MC-101 MIDI device found. Plug it in, then try again."
        case .notConnected: return "The MC-101 is not connected."
        }
    }
}

@MainActor
final class DeviceBridge: ObservableObject {
    enum State: Equatable { case disconnected, connected }

    @Published private(set) var state: State = .disconnected
    @Published private(set) var projectName: String = ""
    @Published private(set) var clipGrid: [[String]] = []
    @Published var lastError: String?

    private var transport: CoreMIDITransport?
    private var client: MCClient?
    private let midiQueue = DispatchQueue(label: "com.esaba.mc101.midi", qos: .userInitiated)

    // MARK: - Discovery

    func availableSources() -> [String] { CoreMIDITransport.availableSources() }
    func availableDestinations() -> [String] { CoreMIDITransport.availableDestinations() }

    /// Best-guess the MC-101's MIDI endpoints by name before the user picks manually.
    func guessRolandSource() -> String? {
        availableSources().first { $0.fuzzyMatchesMC101 }
    }
    func guessRolandDestination() -> String? {
        availableDestinations().first { $0.fuzzyMatchesMC101 }
    }

    // MARK: - Connect / disconnect

    func connect(sourceName: String, destinationName: String) throws {
        let t = try CoreMIDITransport(sourceName: sourceName, destinationName: destinationName)
        let c = MCClient(transport: t, modelID: .mc101) // Roland model 0x5E
        transport = t
        client = c
        state = .connected
        do {
            try refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Connect using the first endpoint that looks like an MC-101/Roland device.
    func autoConnect() throws {
        guard let src = guessRolandSource(), let dst = guessRolandDestination() else {
            throw BridgeError.noDeviceFound
        }
        try connect(sourceName: src, destinationName: dst)
    }

    func disconnect() {
        client = nil
        transport = nil
        projectName = ""
        clipGrid = []
        state = .disconnected
    }

    // MARK: - Read state

    /// Read project name (`0x10` layer) and the full clip-name grid (`0x20` layer).
    func refresh() throws {
        guard let c = client else { return }
        let snapshot: (String, [[String]]) = try midiQueue.sync {
            let name = Self.ascii(try c.read(address: 0x10000000, count: 16))
            var grid: [[String]] = []
            for track in 0..<c.numTracks {
                var row: [String] = []
                for clip in 0..<16 {
                    let addr = try c.addresses.clipBase(track: track, clip: clip)
                    row.append(Self.ascii(try c.read(address: addr, count: 12)))
                }
                grid.append(row)
            }
            return (name, grid)
        }
        projectName = snapshot.0
        clipGrid = snapshot.1
    }

    // MARK: - Touch control

    /// Launch a clip (1-based, front-panel numbering). Non-blocking Program Change.
    func selectClip(trackNumber: Int, clipNumber: Int) throws {
        try client?.selectClip(trackNumber: trackNumber, clipNumber: clipNumber)
    }

    /// Launch a scene (1-based). Non-blocking Program Change on the control channel.
    func selectScene(_ sceneNumber: Int) throws {
        try client?.selectScene(sceneNumber: sceneNumber)
    }

    // MARK: - Helpers

    private static func ascii(_ bytes: [UInt8]) -> String {
        let printable = bytes.prefix { $0 >= 0x20 && $0 < 0x7F }
        return String(bytes: Array(printable), encoding: .ascii)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
}

private extension String {
    var fuzzyMatchesMC101: Bool {
        let lower = lowercased()
        return lower.contains("mc") || lower.contains("roland")
    }
}