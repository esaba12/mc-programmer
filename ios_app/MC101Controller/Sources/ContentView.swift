import SwiftUI

struct ContentView: View {
    @StateObject private var bridge = DeviceBridge()
    @State private var showDevicePicker = false

    var body: some View {
        NavigationStack {
            Group {
                if bridge.state == .connected {
                    connectedView
                } else {
                    disconnectedView
                }
            }
            .navigationTitle("MC-101")
        }
        .preferredColorScheme(.dark)
        .tint(.orange)
        .sheet(isPresented: $showDevicePicker) {
            DevicePickerView(bridge: bridge)
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(bridge.lastError ?? "")
        }
    }

    // MARK: - Connected

    private var connectedView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Text(bridge.projectName.isEmpty ? "—" : bridge.projectName)
                    .font(.headline.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Disconnect") { bridge.disconnect() }
                    .font(.footnote)
            }

            if !bridge.clipGrid.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(bridge.clipGrid.indices, id: \.self) { track in
                            trackSection(track: track)
                        }
                        sceneStrip
                    }
                }
            }

            Spacer()
        }
        .padding()
    }

    private func trackSection(track: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TRACK \(track + 1)")
                .font(.caption.monospaced().bold())
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                      spacing: 8) {
                ForEach(bridge.clipGrid[track].indices, id: \.self) { clip in
                    Button {
                        launch(track: track, clip: clip)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(clip + 1)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Text(bridge.clipGrid[track][clip].isEmpty
                                 ? "empty" : bridge.clipGrid[track][clip])
                                .font(.footnote.monospaced())
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .padding(8)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var sceneStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SCENES")
                .font(.caption.monospaced().bold())
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(1...16, id: \.self) { scene in
                        Button {
                            do { try bridge.selectScene(scene) }
                            catch { bridge.lastError = error.localizedDescription }
                        } label: {
                            Text("\(scene)")
                                .font(.subheadline.monospaced().bold())
                                .frame(width: 40, height: 40)
                                .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func launch(track: Int, clip: Int) {
        do { try bridge.selectClip(trackNumber: track + 1, clipNumber: clip + 1) }
        catch { bridge.lastError = error.localizedDescription }
    }

    // MARK: - Disconnected

    private var disconnectedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "cable.connector.slash")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Plug the MC-101 into this iPad over USB")
                .font(.headline)
            Button {
                do { try bridge.autoConnect() }
                catch { bridge.lastError = error.localizedDescription }
            } label: {
                Label("Connect", systemImage: "cable.connector")
            }
            .buttonStyle(.borderedProminent)
            Button("Choose device…") { showDevicePicker = true }
                .font(.footnote)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { bridge.lastError != nil },
            set: { if !$0 { bridge.lastError = nil } }
        )
    }
}

struct DevicePickerView: View {
    @ObservedObject var bridge: DeviceBridge
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSource: String?
    @State private var selectedDestination: String?

    var body: some View {
        NavigationStack {
            List {
                Section("MIDI source (from MC-101)") {
                    ForEach(bridge.availableSources(), id: \.self) { name in
                        row(name, isSelected: selectedSource == name) { selectedSource = name }
                    }
                }
                Section("MIDI destination (to MC-101)") {
                    ForEach(bridge.availableDestinations(), id: \.self) { name in
                        row(name, isSelected: selectedDestination == name) { selectedDestination = name }
                    }
                }
            }
            .navigationTitle("MIDI devices")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Connect") { applySelection() }
                        .disabled(selectedSource == nil || selectedDestination == nil)
                }
            }
        }
    }

    private func row(_ name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name)
                Spacer()
                if isSelected { Image(systemName: "checkmark") }
            }
        }
    }

    private func applySelection() {
        guard let src = selectedSource, let dst = selectedDestination else { return }
        do { try bridge.connect(sourceName: src, destinationName: dst) }
        catch { bridge.lastError = error.localizedDescription }
        dismiss()
    }
}