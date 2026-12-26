import Foundation

@main
struct DeviceTests {
    static func main() throws {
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
        precondition(list[2].connection == "Wireless" && list[2].title == "Pixel 8")
        precondition(list.filter(\.ready).count == 3)
        precondition(Device.parse("List of devices attached\n\n").isEmpty)
        if CommandLine.arguments.contains("--live") {
            let tools = Tools()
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
