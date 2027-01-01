import Foundation
import Darwin

struct Device: Identifiable, Equatable {
    let id: String
    let state: String
    let model: String?
    var serverPort: Int? = nil
    var adbPath: String? = nil
    var avdName: String? = nil
    var emulatorPID: Int?
    var residentKB: Int?
    var ramLabel: String? {
        guard let residentKB else { return nil }
        return "RAM " + ByteCountFormatter.string(fromByteCount: Int64(residentKB) * 1024, countStyle: .memory)
    }
    var key: String { "\(serverPort ?? 5037):\(id)" }

    var ready: Bool { state == "device" }
    var emulator: Bool { id.hasPrefix("emulator-") }
    var connection: String {
        if emulator { return "Emulator" }
        return id.contains(":") || id.contains("._adb-tls-connect.") ? "Wireless" : "USB"
    }
    var title: String {
        if emulator { return avdName ?? ("Emulator " + id.dropFirst(9)) }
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

    static func parseAVDName(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.count == 2, lines.last == "OK" else { return nil }
        let name = lines[0].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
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
    let serverPort: Int?
    let adbPath: String?

    init(serverPort: Int? = nil, adbPath: String? = nil) {
        self.serverPort = serverPort
        self.adbPath = adbPath
    }

    private var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let serverPort {
            env.removeValue(forKey: "ADB_SERVER_SOCKET")
            env["ANDROID_ADB_SERVER_PORT"] = String(serverPort)
        }
        return env
    }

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

    private func runADB(_ adb: String, _ arguments: [String], timeout: TimeInterval,
                        captureErrors: Bool = false) throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: adb)
        process.arguments = arguments
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = captureErrors ? pipe : FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if process.isRunning { process.terminate() }
        }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }

    func devices() throws -> [Device] {
        guard let adb = adbPath ?? find("adb") else {
            throw ToolError("Install Android SDK Platform-Tools to find devices.")
        }
        let (status, output) = try runADB(adb, ["devices", "-l"], timeout: 8, captureErrors: true)
        guard status == 0, output.contains("List of devices attached") else {
            throw ToolError(output.split(whereSeparator: \.isNewline).last.map(String.init)
                            ?? "ADB did not respond. Try refreshing.")
        }
        return Device.parse(output).map { item in
            var device = item
            device.serverPort = serverPort
            device.adbPath = adb
            if device.ready && device.emulator,
               let (status, output) = try? runADB(adb, ["-s", device.id, "emu", "avd", "name"], timeout: 1),
               status == 0 {
                device.avdName = Device.parseAVDName(output)
            }
            return device
        }
    }

    func shutdown(_ device: Device) throws {
        guard device.ready, device.emulator, let pid = device.emulatorPID,
              let adb = device.adbPath, let name = device.avdName,
              let port = Int(device.id.dropFirst(9)),
              try ServerDiscovery.emulatorPorts()[port] == pid else {
            throw ToolError("Emulator changed or stopped. Refresh and try again.")
        }
        let target = ["-s", device.id, "emu"]
        let (status, output) = try runADB(adb, target + ["avd", "name"], timeout: 2)
        guard status == 0, Device.parseAVDName(output) == name else {
            throw ToolError("Couldn’t verify the emulator name. Refresh and try again.")
        }
        let (code, response) = try runADB(adb, target + ["kill"], timeout: 5)
        guard code == 0, !response.contains("KO:") else {
            throw ToolError("Couldn’t shut down \(name).")
        }
    }

    func mirror(_ device: Device) throws -> Process {
        guard let scrcpy = find("scrcpy") else {
            throw ToolError("Install scrcpy with brew install scrcpy, then try again.")
        }
        guard let adb = adbPath ?? find("adb") else { throw ToolError("ADB could not be found.") }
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

struct AdbServer: Equatable {
    let port: Int
    let adbPath: String
}
struct ScanResult {
    let devices: [Device]
    let warning: String?
}
enum ServerDiscovery {
    static func fieldsByPID(_ output: String, commandPrefix: String? = nil) -> [Int: [String]] {
        var result: [Int: [String]] = [:]
        var pid: Int?
        var matchesCommand = false
        for line in output.split(whereSeparator: \.isNewline) {
            guard let kind = line.first else { continue }
            switch kind {
            case "p":
                pid = Int(line.dropFirst())
                matchesCommand = false
            case "c": matchesCommand = commandPrefix.map { line.dropFirst().hasPrefix($0) } ?? (line.dropFirst() == "adb")
            case "n":
                if matchesCommand, let pid { result[pid, default: []].append(String(line.dropFirst())) }
            default: break
            }
        }
        return result
    }
    static func parse(processes: String, listeners: String, executables: String) -> [AdbServer] {
        let sockets = fieldsByPID(listeners)
        let paths = fieldsByPID(executables)
        var found: [AdbServer] = []
        var seen = Set<Int>()
        for line in processes.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard words.count >= 3, let pid = Int(words[0]),
                  words.contains("server") else { continue }
            let port: Int?
            if let i = words.firstIndex(of: "-L"), i + 1 < words.count {
                let socket = words[i + 1]
                guard socket.hasPrefix("tcp:") else { continue }
                port = Int(socket.split(separator: ":").last ?? "")
            } else if let i = words.firstIndex(of: "-P"), i + 1 < words.count {
                port = Int(words[i + 1])
            } else { port = 5037 }
            guard let port, (1...65535).contains(port), !seen.contains(port) else { continue }
            let listening = (sockets[pid] ?? []).contains { name in
                guard let colon = name.lastIndex(of: ":") else { return false }
                let host = String(name[..<colon])
                let local = ["127.0.0.1", "0.0.0.0", "*", "[::1]", "[::]"].contains(host)
                return local && Int(name[name.index(after: colon)...]) == port
            }
            guard listening, let path = (paths[pid] ?? []).first(where: {
                URL(fileURLWithPath: $0).lastPathComponent == "adb"
            }) else { continue }
            found.append(AdbServer(port: port, adbPath: path))
            seen.insert(port)
        }
        return found.sorted { $0.port < $1.port }
    }
    private static func run(_ path: String, _ args: [String], noMatchesOK: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
            if process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 || (noMatchesOK && process.terminationStatus == 1) else {
            throw ToolError("Could not discover local ADB servers.")
        }
        return String(decoding: data, as: UTF8.self)
    }
    static func discover() throws -> [AdbServer] {
        let processes = try run("/bin/ps", ["-axo", "pid=,args="])
        let listeners = try run("/usr/sbin/lsof", ["-nP", "-a", "-c", "adb", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"], noMatchesOK: true)
        let executables = try run("/usr/sbin/lsof", ["-nP", "-a", "-c", "adb", "-d", "txt", "-F", "pcn"], noMatchesOK: true)
        return parse(processes: processes, listeners: listeners, executables: executables)
            .filter { FileManager.default.isExecutableFile(atPath: $0.adbPath) }
    }
    static func portIsFree(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr = in_addr(s_addr: in_addr_t(INADDR_ANY))
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    static func emulatorPorts() throws -> [Int: Int] {
        let sockets = try run("/usr/sbin/lsof", ["-nP", "-a", "-c", "qemu-system", "-iTCP",
                                                 "-sTCP:LISTEN", "-Fpcn"], noMatchesOK: true)
        return consolePorts(sockets)
    }

    static func consolePorts(_ sockets: String) -> [Int: Int] {
        var result = [Int: Int]()
        for (pid, addresses) in fieldsByPID(sockets, commandPrefix: "qemu-system-") {
            let ports = Set(addresses.compactMap { address -> Int? in
                guard address.hasPrefix("127.0.0.1:") || address.hasPrefix("[::1]:"),
                      let value = address.split(separator: ":").last else { return nil }
                return Int(value)
            })
            // Android listens on consecutive console and ADB ports.
            for port in ports where ports.contains(port + 1) {
                result[port] = pid
            }
        }
        return result
    }

    private static func addMemoryUsage(to devices: inout [Device]) {
        guard devices.contains(where: { $0.emulator }),
              let ports = try? emulatorPorts(), !ports.isEmpty else { return }
        let stats = (try? run("/bin/ps", ["-o", "pid=,rss=", "-p",
                                         Set(ports.values).map(String.init).joined(separator: ",")])) ?? ""
        var rss = [Int: Int]()
        for line in stats.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.count == 2, let pid = Int(fields[0]) { rss[pid] = Int(fields[1]) }
        }
        for i in devices.indices where devices[i].emulator {
            guard let port = Int(devices[i].id.dropFirst(9)), let pid = ports[port] else { continue }
            devices[i].emulatorPID = pid
            devices[i].residentKB = rss[pid]
        }
    }

    static func scan() throws -> ScanResult {
        var warnings: [String] = []
        let servers: [AdbServer]
        do { servers = try discover() }
        catch {
            throw ToolError("Automatic ADB discovery failed: \(error.localizedDescription)")
        }
        var devices: [Device] = []
        var succeeded = 0
        for server in servers {
            do {
                devices += try Tools(serverPort: server.port, adbPath: server.adbPath).devices()
                succeeded += 1
            } catch { warnings.append("ADB \(server.port): \(error.localizedDescription)") }
        }
        if servers.isEmpty {
            let port = 5037
            if portIsFree(port) {
                do { devices += try Tools(serverPort: port).devices(); succeeded += 1 }
                catch { warnings.append("ADB \(port): \(error.localizedDescription)") }
            } else { warnings.append("ADB \(port): unidentified listener; not probing it.") }
        }
        guard succeeded > 0 else { throw ToolError(warnings.joined(separator: "\n")) }
        addMemoryUsage(to: &devices)
        return ScanResult(devices: devices, warning: warnings.isEmpty ? nil : warnings.joined(separator: "\n"))
    }
}
