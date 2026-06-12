# FanControlApp

macOS menu bar fan monitor and fan-control experiment for Apple Silicon Macs.

The latest packaged installer is kept at the repository root:

```bash
open FanControl-Installer-1.0.5.dmg
```

## Features

- Menu bar status item with fan icon and current temperature, without RPM text.
- Temperature color mapping:
  - `<55℃`: green
  - `55-69℃`: yellow
  - `70-84℃`: deep orange `#FF9500`
  - `>=85℃`: red
  - no data: gray
- Fan icon uses the filled system fan glyph in the menu bar.
- Auto mode uses white icon; any manual fan mode uses `#0A84FF`.
- Fan modes in the popover: Auto, Normal, Boost, Max.
- Direct fan target changes switch to manual mode immediately.
- Auto mode still reads and displays fan RPM.
- Before sleep or screen sleep, the app restores fans to Auto; after wake, it reapplies the previous manual targets.
- App bundle icon uses the 08B-style blue fan logo.

## Requirements

- macOS 12.0+
- Apple Silicon Mac
- Xcode Command Line Tools:

```bash
xcode-select --install
```

## Build

```bash
chmod +x build.sh
./build.sh
```

The app bundle is generated at:

```bash
build/FanControl.app
```

## Install Helper

Manual fan control requires the privileged helper:

```bash
sudo ./install-helper.sh
```

The packaged DMG installs the app, helper, and LaunchDaemon together.

## Package DMG

```bash
chmod +x package-dmg.sh
./package-dmg.sh 1.0.5
```

The script creates a minimal installer DMG with only:

- `/Applications/FanControl.app`
- `/Library/PrivilegedHelperTools/com.local.fancontrol.helper`
- `/Library/LaunchDaemons/com.local.fancontrol.helper.plist`

## Project Layout

```text
FanControl/
├── AppDelegate.swift
├── FanControlHelper.swift
├── FanManager.swift
├── HIDSensorService.swift
├── HelperClient.swift
├── PopoverView.swift
├── SMCService.swift
└── main.swift

AppIcon.iconset/
pkg-assets/
build.sh
install-helper.sh
package-dmg.sh
Info.plist
```

## Notes

- Apple does not provide a public fan-control API for third-party macOS apps.
- Apple Silicon fan control depends on SMC keys and a privileged helper.
- Use at your own risk.

