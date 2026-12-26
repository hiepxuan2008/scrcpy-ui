import SwiftUI

@main
struct ScrcpyMenu: App {
    @StateObject private var store = DeviceStore()

    var body: some Scene {
        MenuBarExtra("Scrcpy Menu", systemImage: "iphone") {
            PickerPanel(store: store)
        }.menuBarExtraStyle(.window)
    }
}

@MainActor
final class DeviceStore: ObservableObject {
    @Published var devices: [Device] = []
    @Published var scanning = false
    @Published var scanError: String?
    @Published var launchError: String?
    @Published private(set) var sessions: [String: Process] = [:]

    func refresh() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        do {
            let list = try await Task.detached { try Tools().devices() }.value
            if devices != list { devices = list }
            scanError = nil
        } catch {
            devices = []
            scanError = error.localizedDescription
        }
    }

    func toggle(_ device: Device) {
        launchError = nil
        if let session = sessions[device.id] {
            if session.isRunning { session.terminate() }
            return
        }
        guard device.ready else { return }
        do {
            let process = try Tools().mirror(device)
            process.terminationHandler = { [weak self] finished in
                Task { @MainActor in
                    self?.sessions[device.id] = nil
                    if finished.terminationReason == .exit && finished.terminationStatus != 0 {
                        self?.launchError = "scrcpy exited for \(device.id) (code \(finished.terminationStatus)). Check the connection and try again."
                    }
                }
            }
            try process.run()
            sessions[device.id] = process
        } catch {
            launchError = error.localizedDescription
        }
    }
}

struct PickerPanel: View {
    @ObservedObject var store: DeviceStore
    @State private var hovered: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("scrcpy").font(.title2.bold())
                Spacer()
                Button { Task { await store.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(store.scanning)
                .help("Refresh devices")
                .accessibilityLabel("Refresh devices")
                .keyboardShortcut("r")
            }.padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            if store.devices.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: store.scanError == nil ? "cable.connector" : "exclamationmark.triangle")
                        .font(.title).foregroundStyle(.secondary)
                    Text(store.scanError != nil ? "Can’t list devices" :
                            store.scanning ? "Looking for devices…" : "No devices found").bold()
                    Text(store.scanError ?? "Connect a device with USB debugging enabled or start an Android emulator.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.devices) { device in
                            row(device)
                        }
                    }.padding(6)
                }
                .frame(height: CGFloat(min(6, store.devices.count) * 68 + 12))
            }
            if let error = store.launchError {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Button { store.launchError = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss")
                }.padding(12)
            }
            Divider()
            HStack {
                Text("\(store.devices.filter(\.ready).count) ready")
                Spacer()
                Button("Quit scrcpy menu") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).keyboardShortcut("q")
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 386)
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func row(_ device: Device) -> some View {
        let active = store.sessions[device.id] != nil
        return Button { store.toggle(device) } label: {
            HStack(spacing: 12) {
                Image(systemName: device.emulator ? "desktopcomputer" : "iphone")
                    .font(.system(size: 20)).frame(width: 26)
                    .foregroundStyle(device.ready ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.title).font(.headline)
                    Text(device.id).font(.system(.caption, design: .monospaced))
                        .truncationMode(.middle).foregroundStyle(.secondary)
                    Text(active ? "Mirroring" : device.detail).font(.caption)
                        .foregroundStyle(active ? Color.green : .secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if device.ready || active {
                    Label(active ? "Stop" : "Mirror", systemImage: active ? "stop.fill" : "play.fill")
                        .font(.callout.weight(.medium)).fixedSize()
                        .foregroundStyle(active ? Color.red : Color.accentColor)
                }
            }
            .padding(.horizontal, 10).frame(height: 68)
            .background(hovered == device.id ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!device.ready && !active)
        .onHover { hovered = $0 ? device.id : nil }
        .help(device.id)
    }
}
