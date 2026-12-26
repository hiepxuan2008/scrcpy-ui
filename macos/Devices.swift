import Foundation

struct Device: Identifiable, Equatable {
    let id: String
    let state: String
    let model: String?

    var ready: Bool { state == "device" }
    var emulator: Bool { id.hasPrefix("emulator-") }
    var connection: String {
        if emulator { return "Emulator" }
        return id.contains(":") || id.contains("._adb-tls-connect.") ? "Wireless" : "USB"
    }
    var title: String {
        if emulator { return "Emulator " + id.dropFirst(9) }
        return model ?? "Android device"
    }
    var detail: String {
        switch state {
        case "device": return emulator ? (model ?? "Android") : connection
        case "unauthorized": return "Allow USB debugging on the device"
        case "offline": return "Offline · Reconnect the device"
        default: return state.capitalized
        }
    }

    static func parse(_ output: String) -> [Device] {
        var seen = Set<String>()
        return output.split(whereSeparator: \.isNewline)
            .drop(while: { !$0.hasPrefix("List of devices attached") })
            .dropFirst().compactMap { line in
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.count >= 2, fields[0] != "*",
                      seen.insert(String(fields[0])).inserted else { return nil }
                let model = fields.first { $0.hasPrefix("model:") }?.dropFirst(6)
                return Device(id: String(fields[0]), state: String(fields[1]),
                              model: model?.replacingOccurrences(of: "_", with: " "))
            }
    }
}

struct Tools {
    private let environment = ProcessInfo.processInfo.environment

    func find(_ name: String) -> String? {
        var dirs = (environment["PATH"] ?? "").components(separatedBy: ":")
        for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let sdk = environment[key] { dirs.append(sdk + "/platform-tools") }
        }
        dirs += [NSHomeDirectory() + "/Library/Android/sdk/platform-tools",
                 "/opt/homebrew/bin", "/usr/local/bin"]
        return dirs.filter { $0.hasPrefix("/") }.map { $0 + "/" + name }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func devices() throws -> [Device] {
        guard let adb = find("adb") else {
            throw ToolError("Install Android SDK Platform-Tools to find devices.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: adb)
        process.arguments = ["devices", "-l"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
            if process.isRunning { process.terminate() }
        }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0, output.contains("List of devices attached") else {
            throw ToolError(output.split(whereSeparator: \.isNewline).last.map(String.init)
                            ?? "ADB did not respond. Try refreshing.")
        }
        return Device.parse(output)
    }

    func mirror(_ device: Device) throws -> Process {
        guard let scrcpy = find("scrcpy") else {
            throw ToolError("Install scrcpy with brew install scrcpy, then try again.")
        }
        guard let adb = find("adb") else { throw ToolError("ADB could not be found.") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpy)
        process.arguments = ["--serial", device.id]
        var env = environment
        env["ADB"] = adb
        process.environment = env
        return process
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
