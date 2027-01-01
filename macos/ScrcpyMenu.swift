import ServiceManagement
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

    func sessionKey(_ device: Device) -> String {
        device.key
    }

    func refresh() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        do {
            let result = try await Task.detached { try ServerDiscovery.scan() }.value
            if devices != result.devices { devices = result.devices }
            scanError = result.warning
        } catch {
            devices = []
            scanError = error.localizedDescription
        }
    }

    @Published var shuttingDown: Set<String> = []

    func shutdown(_ device: Device) async {
        guard shuttingDown.insert(device.id).inserted else { return }
        defer { shuttingDown.remove(device.id) }
        launchError = nil
        do {
            try await Task.detached {
                try Tools(serverPort: device.serverPort, adbPath: device.adbPath).shutdown(device)
            }.value
            await refresh()
        } catch {
            launchError = error.localizedDescription
        }
    }

    func toggle(_ device: Device) {
        launchError = nil
        let key = sessionKey(device)
        if let session = sessions[key] {
            if session.isRunning { session.terminate() }
            return
        }
        guard device.ready else { return }
        do {
            let process = try Tools(serverPort: device.serverPort, adbPath: device.adbPath).mirror(device)
            process.terminationHandler = { [weak self] finished in
                Task { @MainActor in
                    self?.sessions[key] = nil
                    if finished.terminationReason == .exit && finished.terminationStatus != 0 {
                        self?.launchError = "scrcpy exited for \(device.id) (code \(finished.terminationStatus)). Check the connection and try again."
                    }
                }
            }
            try process.run()
            sessions[key] = process
        } catch {
            launchError = error.localizedDescription
        }
    }
}

private struct LoginItemControl: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Launch at Mac Sign-In", isOn: Binding(
                    get: { status == .enabled },
                    set: update
                ))
                .toggleStyle(.checkbox)
                .disabled(status == .requiresApproval)
                Spacer()
                if status == .requiresApproval {
                    Button("Approve in System Settings…") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                    .buttonStyle(.link)
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .onAppear {
            status = SMAppService.mainApp.status
            failure = nil
        }
    }

    private func update(_ enabled: Bool) {
        let service = SMAppService.mainApp
        failure = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            failure = "Couldn’t change Launch at Mac Sign-In. \(error.localizedDescription)"
        }
        status = service.status
    }
}

struct PickerPanel: View {
    @ObservedObject var store: DeviceStore
    @State private var pendingShutdown: Device?
    @State private var hovered: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("scrcpy").font(.title2.bold())
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("v\(version)").font(.subheadline).foregroundStyle(.secondary)
                }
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
                        ForEach(store.devices, id: \.key) { device in
                            row(device)
                        }
                    }.padding(6)
                }
                .frame(height: CGFloat(min(6, store.devices.count) * 68 + 12))
            }
            if let warning = store.scanError, !store.devices.isEmpty {
                Text(warning).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true).padding(12)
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
            LoginItemControl()
            Divider()
            HStack {
                Text("\(store.devices.filter(\.ready).count) ready")
                Spacer()
                Button("Quit scrcpy menu") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).keyboardShortcut("q")
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 436)
        .onDisappear { pendingShutdown = nil }
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func row(_ device: Device) -> some View {
        let active = store.sessions[store.sessionKey(device)] != nil
        return HStack(spacing: 6) {
            if let target = pendingShutdown, target.key == device.key, target.emulatorPID == device.emulatorPID {
                VStack(alignment: .leading) {
                    Text("Shut down \(target.title)?").bold().lineLimit(1)
                    Text("\(target.id) · Unsaved work may be lost.").font(.caption)
                }
                Spacer()
                Button("Cancel") { pendingShutdown = nil }
                Button("Shut Down", role: .destructive) {
                    pendingShutdown = nil
                    Task { await store.shutdown(target) }
                }
            } else {
                mirrorButton(device, active: active)
                if device.emulatorPID != nil && device.avdName != nil && device.ready {
                    Button { pendingShutdown = device } label: {
                        Image(systemName: "power").foregroundStyle(.red).frame(width: 28, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Shut down \(device.title) on all ADB servers")
                    .accessibilityLabel("Shut down \(device.title)")
                }
            }
        }
        .disabled(store.shuttingDown.contains(device.id))
        .padding(.horizontal, 10).frame(height: 68)
    }

    private func mirrorButton(_ device: Device, active: Bool) -> some View {
        Button { store.toggle(device) } label: {
            HStack(spacing: 12) {
                Image(systemName: device.emulator ? "desktopcomputer" : "iphone")
                    .font(.system(size: 20)).frame(width: 26)
                    .foregroundStyle(device.ready ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.title).font(.headline)
                    Text(device.id + (device.ramLabel.map { " · " + $0 } ?? "")).font(.system(.caption, design: .monospaced))
                        .truncationMode(.middle).foregroundStyle(.secondary)
                    Text((active ? "Mirroring" : device.detail) + " · ADB \(device.serverPort ?? 5037)").font(.caption)
                        .foregroundStyle(active ? Color.green : .secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if device.ready || active {
                    Label(active ? "Stop" : "Mirror", systemImage: active ? "stop.fill" : "play.fill")
                        .font(.callout.weight(.medium)).fixedSize()
                        .foregroundStyle(active ? Color.red : Color.accentColor)
                }
            }
            .frame(height: 68)
            .background(hovered == device.id ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!device.ready && !active)
        .onHover { hovered = $0 ? device.id : nil }
        .help(device.avdName.map { "\($0) · \(device.id)" } ?? device.id)
    }
}
