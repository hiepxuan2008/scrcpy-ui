import Foundation

@main
struct DeviceTests {
    static func main() throws {
        let ports = ServerDiscovery.consolePorts("p42\ncqemu-system-aarch64\nn127.0.0.1:5555\nn127.0.0.1:5554\np43\ncadb\nn127.0.0.1:5037")
        precondition(ports == [5554: 42])
        let list = Device.parse("""
        * daemon started successfully *
        List of devices attached
        emulator-5556 device product:sdk model:sdk_gphone64_arm64
        emulator-5600 device product:sdk model:sdk_gphone64_arm64
        192.168.0.1:5555 device model:Pixel_8 transport_id:12
        abc unauthorized
        def offline
        abc unauthorized
        """)
        precondition(list.count == 5)
        precondition(list[0].title == "Emulator 5556" && list[1].title == "Emulator 5600")
        var named = list[0]
        named.avdName = Device.parseAVDName("Checkout_Verify\r\nOK\r\n")
        precondition(Device.parseAVDName("KO: unavailable") == nil)
        precondition(named.title == "Checkout_Verify" && named.id == "emulator-5556")
        precondition(list[2].connection == "Wireless" && list[2].title == "Pixel 8")
        precondition(list.filter(\.ready).count == 3)
        precondition(Device.parse("List of devices attached\n\n").isEmpty)
        if CommandLine.arguments.contains("--live") {
            let args = CommandLine.arguments
            let port: Int?
            if let i = args.firstIndex(of: "--port") {
                guard i + 1 < args.count, let value = Int(args[i + 1]), (1...65535).contains(value) else {
                    fatalError("--port requires a number from 1 to 65535")
                }
                port = value
            } else { port = nil }
            let tools = Tools(serverPort: port)
            if let port {
                let probe = try tools.mirror(Device(id: "test", state: "device", model: nil))
                precondition(probe.environment?["ANDROID_ADB_SERVER_PORT"] == String(port))
                precondition(probe.environment?["ADB_SERVER_SOCKET"] == nil)
            }
            let devices = try tools.devices()
            for device in devices where device.ready {
                let process = try tools.mirror(device)
                precondition(process.arguments == ["--serial", device.id])
                precondition(process.environment?["ADB"] == tools.find("adb"))
                print(device.title, process.arguments ?? [])
            }
            print("Detected", devices.count, "devices")
        }
        print("Tests passed")
    }
}
