# Scrcpy Menu

A native menu bar picker for macOS 13 or later. It runs the installed
`scrcpy` executable. Building the Android server or the C client is unnecessary.

<img src="../assets/scrcpy-menu.png" width="386" alt="Scrcpy Menu showing Mirror controls for a USB phone, a wireless phone, and an emulator" />

## Download and install

[Download the universal ZIP](https://github.com/hiepxuan2008/scrcpy-ui/releases/download/menu-v1.2/Scrcpy-Menu-1.2-macOS-universal.zip)
for Apple Silicon and Intel Macs. Install [scrcpy and ADB](../doc/macos.md)
separately. Unzip the download, move **Scrcpy Menu.app** to Applications,
and open it.

The app is ad hoc signed and has not been notarized by Apple. macOS may
block it on first launch. The [release page](https://github.com/hiepxuan2008/scrcpy-ui/releases/tag/menu-v1.2)
includes a SHA-256 checksum.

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

## Use the picker

Click the phone icon in the menu bar. Choose **Mirror** on the row matching
the device serial. USB devices, running emulators and already connected
wireless devices appear in the list. The picker checks ADB every three
seconds while open. Press Command-R to refresh immediately.

The picker discovers identifiable local ADB servers and combines their devices,
including emulators and physical devices. It uses each server's own adb
executable for listing and mirroring. Discovery depends on local process and
listener visibility; failures are reported in the picker.

If no server is discovered, the picker uses the default port 5037 only when it
is free. It does not probe an occupied port whose server cannot be identified.

In the local build, enable **Launch at Mac Sign-In** to reopen Scrcpy Menu whenever
you sign in, including after restarting your Mac. If macOS requires approval,
choose **Approve in System Settings…** and enable Scrcpy Menu. Mirroring
still starts manually.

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

Discovery parser and occupied-port checks:

```sh
swiftc -module-cache-path macos/build/modules macos/Devices.swift macos/DiscoveryTests.swift -o macos/build/discovery-tests
macos/build/discovery-tests
macos/build/discovery-tests --auto-live
```

The optional live check lists devices across discovered servers and verifies
mirror launch arguments without starting a mirror.