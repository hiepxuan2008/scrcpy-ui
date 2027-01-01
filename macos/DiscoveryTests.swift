import Foundation
import Darwin

@main
struct DiscoveryTests {
    static func main() throws {
        let processes = "10 adb -L tcp:5037 fork-server server\n20 adb -L tcp:localhost:5138 fork-server server\n30 adb -L tcp:6000 fork-server server\n40 notadb -L tcp:7000 server\n50 adb -L tcp:8000 devices\n60 adb -L tcp:99999 server\n"
        let listeners = "p10\ncadb\nn127.0.0.1:5037\nn127.0.0.1:6001\np20\ncadb\nn[::1]:5138\np30\ncadb\nn127.0.0.1:6001\np40\ncnotadb\nn*:7000\np50\ncadb\nn*:8000\np60\ncadb\nn*:99999\n"
        let executables = "p10\ncadb\nn/Android SDK/platform-tools/adb\np20\ncadb\nn/sdk/adb\np30\ncadb\nn/sdk/adb\np40\ncnotadb\nn/sdk/adb\np50\ncadb\nn/sdk/adb\np60\ncadb\nn/sdk/adb\n"
        let servers = ServerDiscovery.parse(processes: processes, listeners: listeners, executables: executables)
        precondition(servers == [AdbServer(port: 5037, adbPath: "/Android SDK/platform-tools/adb"), AdbServer(port: 5138, adbPath: "/sdk/adb")])
        precondition(ServerDiscovery.parse(processes: processes, listeners: "", executables: executables).isEmpty)
        precondition(ServerDiscovery.parse(processes: processes, listeners: listeners, executables: "").isEmpty)
        let spaced = ServerDiscovery.parse(processes: "10 /Android SDK/platform-tools/adb -L tcp:5037 fork-server server", listeners: listeners, executables: executables)
        precondition(spaced == [AdbServer(port: 5037, adbPath: "/Android SDK/platform-tools/adb")])
        var a = Device(id: "same", state: "device", model: nil)
        a.serverPort = 5037
        var b = a
        b.serverPort = 5138
        precondition(a.key != b.key)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        precondition(fd >= 0)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr = in_addr(s_addr: in_addr_t(INADDR_ANY))
        precondition(withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 } })
        precondition(listen(fd, 1) == 0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        precondition(withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) == 0 } })
        precondition(!ServerDiscovery.portIsFree(Int(UInt16(bigEndian: addr.sin_port))))
        close(fd)
        
        if CommandLine.arguments.contains("--auto-live") {
            let result = try ServerDiscovery.scan()
            for device in result.devices {
                print(device.title, device.ramLabel ?? "-", device.id, device.serverPort ?? 5037, device.adbPath ?? "")
                if device.ready {
                    let process = try Tools(serverPort: device.serverPort, adbPath: device.adbPath).mirror(device)
                    precondition(process.environment?["ANDROID_ADB_SERVER_PORT"] == String(device.serverPort ?? 5037))
                    precondition(process.environment?["ADB"] == device.adbPath)
                }
            }
            if let warning = result.warning { print("Warning:", warning) }
            print("Detected", result.devices.count, "devices across servers")
        }
        print("Discovery tests passed")
    }
}
