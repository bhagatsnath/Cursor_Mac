# Cursor for Mac

A macOS menu bar app that receives Bluetooth Low Energy commands from the **Cursor for iPhone & Apple Watch** project (`Cursor_AppleWatch_iPhone`) and sends pointer and keyboard events to the active Mac app.

## Features

- Pointer movement, left and right clicks, scrolling, and drag/release.
- Spotlight, Mission Control, Play/Pause, Return, Delete, Escape, Copy, Paste, and left/right arrow keys.
- Text entry from the controller, with temporary clipboard use for inserting text.
- Menu bar status showing **Device Connected** or **Waiting for Device**. Inactive sessions expire after missed heartbeats, so the status may take roughly 20–25 seconds to return to waiting.

## Requirements

- A Mac with Bluetooth enabled and Accessibility permission for Cursor.
- An iPhone or Apple Watch running the companion controller app.
- Xcode with support for the project's `project.xcproj` format and configured macOS deployment target (currently 27.3).

## Setup and run

1. Configure `Mac Pointer/Secure.swift` using the template below. Use the same key and UUIDs in the controller's `Shared/Secure.swift`.
2. Open `Cursor Mac.xcodeproj` in Xcode. Select the **Cursor Mac** scheme and configure your signing team under **Signing & Capabilities** if needed.
3. Build and run. Cursor appears in the menu bar.
4. Allow Bluetooth access when prompted. In **System Settings → Privacy & Security → Accessibility**, enable Cursor so it can post mouse and keyboard events. Relaunch if requested.
5. Open the controller on your iPhone or Watch and allow Bluetooth access. It scans for the Mac automatically. The menu should change to **Device Connected** after the authenticated connection starts.

Use **Quit** in the menu bar to stop the app. No manual Bluetooth pairing in System Settings is required by the app.

## Configure the local key

`Secure.swift` is intentionally ignored by Git. Both projects need this file to compile, and the Mac and controller must use the **same 32-byte key**.

1. Generate a key locally with `openssl rand -base64 32`.
2. Create `Secure.swift` at the path shown below using the template. Replace `REPLACE_WITH_BASE64_KEY` with the generated value.
3. Copy the same file to the other project using a trusted local transfer. Keep the key out of Git, screenshots, and shared logs.

```swift
import Foundation
import CoreBluetooth
import CryptoKit

let mouseServiceID = CBUUID(string: "7A1E0001-5C3B-4E8A-9D2F-1B6C4A9E0F10")
let mouseCharacteristicID = CBUUID(string: "7A1E0002-5C3B-4E8A-9D2F-1B6C4A9E0F10")
let helloCharacteristicID = CBUUID(string: "7A1E0003-5C3B-4E8A-9D2F-1B6C4A9E0F10")

enum Secure {
    private static let secret = "REPLACE_WITH_BASE64_KEY"
    private static let key: SymmetricKey = {
        guard let data = Data(base64Encoded: secret), data.count == 32 else {
            fatalError("Set a valid 32-byte base64 key in Secure.swift")
        }
        return SymmetricKey(data: data)
    }()

    static func randomNonce() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    static func seal(_ data: Data, context: Data) -> Data? {
        try? ChaChaPoly.seal(data, using: key, authenticating: context).combined
    }

    static func open(_ data: Data, context: Data) -> Data? {
        guard let box = try? ChaChaPoly.SealedBox(combined: data) else { return nil }
        return try? ChaChaPoly.open(box, using: key, authenticating: context)
    }
}
```

The UUIDs must match on both sides. The key is embedded in the built apps, so treat this as a personal-device setup and avoid distributing builds containing your key. If an earlier key was committed or shared, rotate it in both projects. Ignoring a file does not remove it from Git history.

Place the file at `Mac Pointer/Secure.swift` in this repository and `Shared/Secure.swift` in `Cursor_AppleWatch_iPhone`.

## Project layout

- `Mac Pointer/WatchMouseMacApp.swift` — menu bar app and status display.
- `Mac Pointer/MouseServer.swift` — Bluetooth peripheral, authenticated sessions, and command decoding.
- `Mac Pointer/Mouse.swift` — macOS mouse, keyboard, media, and clipboard actions.
- `Mac Pointer/Secure.swift` — local key and shared Bluetooth identifiers, ignored by Git.

## Build check

After creating the local key file:

```sh
xcodebuild -list -project 'Cursor Mac.xcodeproj'
xcodebuild -project 'Cursor Mac.xcodeproj' -scheme 'Cursor Mac' -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

This checks compilation. Run a signed build with the required permissions and a physical controller to verify Bluetooth and input delivery.

## Troubleshooting

- **Waiting for Device:** Ensure Bluetooth is on, the controller is open, and both apps have Bluetooth permission. The Mac reports Bluetooth errors in the menu if setup fails.
- **Authentication fails:** Confirm both apps were rebuilt with identical keys and UUIDs. Restart both apps after changing the key.
- **Connected but input does not work:** Check Accessibility permission for the running build of Cursor. A different build location or signature can require granting permission again.
- **Text is not inserted:** Focus an editable field in the target app. Text entry uses the Mac clipboard temporarily.
- **Missing Secure.swift during build:** Create the ignored local file using the template above.
