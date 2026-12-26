# Scrcpy Menu

A native menu bar picker for macOS 13 or later. It runs the installed
`scrcpy` executable. Building the Android server or the C client is unnecessary.

<img src="../assets/scrcpy-menu.png" width="386" alt="Scrcpy Menu showing Mirror controls for a USB phone, a wireless phone, and an emulator" />

## Build and run

Install Xcode Command Line Tools, [scrcpy and ADB](../doc/macos.md).
From the repository root, run

```sh
./macos/build.sh
open "macos/build/Scrcpy Menu.app"
```

You can copy the app to Applications. It looks for both tools in the launch
environment's PATH, Android SDK platform-tools directories, /opt/homebrew/bin
and /usr/local/bin.

Click the phone icon in the menu bar. Choose **Mirror** on the row matching
the device serial. USB devices, running emulators and already connected
wireless devices appear in the list. The picker checks ADB every three
seconds while open. Press Command-R to refresh immediately.

**Stop** closes a mirror started from this picker. Quitting the picker
leaves open mirrors running. Close those windows directly to end them.

## Test

After building, run

```sh
swiftc -module-cache-path macos/build/modules macos/Devices.swift macos/DeviceTests.swift -o macos/build/tests
macos/build/tests
macos/build/tests --live
```

The live check lists ADB devices and verifies the launch arguments for each
ready device without starting a mirror.
