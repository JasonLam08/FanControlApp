# FanControlApp

## 中文说明

FanControlApp 是一个 macOS 菜单栏风扇监控与风扇控制实验应用，主要面向 Apple Silicon Mac。

最新版安装包放在仓库根目录：

```bash
open FanControl-Installer-1.0.5.dmg
```

### 功能

- 菜单栏显示风扇图标和当前温度，不显示 RPM 数字。
- 温度按区间变色：
  - `<55℃`：绿色
  - `55-69℃`：黄色
  - `70-84℃`：深橙色 `#FF9500`
  - `>=85℃`：红色
  - 无数据：灰色
- 菜单栏风扇图标使用系统 `fan.fill` 四叶扇图标。
- 自动模式下图标为白色；任一风扇处于手动模式时图标变为 `#0A84FF` 蓝色。
- 弹窗内提供风扇模式：Auto、Normal、Boost、Max。
- 支持每日定时：可设置开始/结束时间及 Normal、Boost、Max 模式，支持跨午夜时段。
- 定时结束会恢复 Apple Auto；应用重启、系统时间变化、睡眠和唤醒后会自动校准当前时段。
- Auto 按钮提供 3 秒可取消窗口；紧接着选择 Normal、Boost 或 Max 时不会先触发硬件停转。
- 从已停转的 Auto 切到 Normal/Boost 时会短暂使用 Max 助推，检测到实际 RPM 后自动回落到所选目标。
- 手动模式和目标转速均会通过 SMC 读回校验；失败时恢复 Apple Auto。
- 调节风扇目标转速会立即进入手动模式，不需要额外点击 Set。
- Auto 模式下仍会读取并展示风扇 RPM。
- 睡眠或熄屏前会自动恢复风扇为 Auto；未启用定时时，唤醒后恢复之前的手动目标，启用定时时则按当前时段重新校准。
- App 图标使用 08B 风格的蓝色风扇图案。

### 界面截图

![菜单栏状态](docs/screenshots/menu-bar-status.png)

菜单栏只显示风扇图标和当前温度，不展示风扇转速。手动模式下风扇图标会变为蓝色，温度文字会根据温度区间变色。

<img src="docs/screenshots/popover-manual-mode.png" alt="手动模式弹窗" width="360">

弹窗中展示 CPU/GPU 温度、两个风扇的当前 RPM、手动目标转速和最大/最小转速。底部的 FAN MODE 可在 Auto、Normal、Boost、Max 之间切换，也可以一键卸载或退出应用。

### 环境要求

- macOS 12.0+
- Apple Silicon Mac
- Xcode Command Line Tools：

```bash
xcode-select --install
```

### 构建

```bash
chmod +x build.sh
./build.sh
```

构建后的 app 位于：

```bash
build/FanControl.app
```

每日定时规则测试：

```bash
swiftc -module-cache-path build/TestModuleCache \
  FanControl/FanSchedule.swift Tests/FanSchedulePolicyTests.swift \
  -o build/FanSchedulePolicyTests
./build/FanSchedulePolicyTests
```

### 安装 Helper

手动风扇控制需要安装 privileged helper：

```bash
sudo ./install-helper.sh
```

仓库根目录的 DMG 安装包会一起安装 app、helper 和 LaunchDaemon。

### 打包 DMG

```bash
chmod +x package-dmg.sh
./package-dmg.sh 1.0.5
# 可选：第二个参数指定导出目录
./package-dmg.sh 1.0.5 /Users/your-name/Downloads
```

打包脚本会生成一个最小安装包，只包含：

- `/Applications/FanControl.app`
- `/Library/PrivilegedHelperTools/com.local.fancontrol.helper`
- `/Library/LaunchDaemons/com.local.fancontrol.helper.plist`

### 项目结构

```text
FanControl/
├── AppDelegate.swift
├── FanControlHelper.swift
├── FanSchedule.swift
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
Tests/FanSchedulePolicyTests.swift
```

### 注意事项

- Apple 没有给第三方 macOS 应用提供公开的风扇控制 API。
- Apple Silicon 风扇控制依赖 SMC key 和 privileged helper。
- 请自行承担使用风险。

---

## English

FanControlApp is a macOS menu bar fan monitor and fan-control experiment for Apple Silicon Macs.

The latest packaged installer is kept at the repository root:

```bash
open FanControl-Installer-1.0.5.dmg
```

### Features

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
- Daily scheduling with start/stop times, Normal/Boost/Max modes, and overnight windows.
- Schedule stop restores Apple Auto; launch, clock changes, sleep, and wake all reconcile the current window.
- Auto has a three-second cancellation window, so choosing Normal, Boost, or Max immediately afterwards does not trigger a hardware spin-down first.
- When stopped fans leave Auto for Normal or Boost, a brief Max spin-up starts the blades before settling on the selected target.
- Manual mode and target RPM are verified through SMC readback; failures restore Apple Auto.
- Direct fan target changes switch to manual mode immediately.
- Auto mode still reads and displays fan RPM.
- Before sleep or screen sleep, the app restores fans to Auto; after wake, it restores manual targets when scheduling is off, or reconciles the current schedule window when scheduling is on.
- App bundle icon uses the 08B-style blue fan logo.

### Screenshots

![Menu bar status](docs/screenshots/menu-bar-status.png)

The menu bar only shows the fan icon and current temperature, without fan RPM. In manual mode, the fan icon turns blue, and the temperature text changes color based on the current temperature range.

<img src="docs/screenshots/popover-manual-mode.png" alt="Manual mode popover" width="360">

The popover shows CPU/GPU temperatures, current RPM for both fans, manual target RPM, and min/max RPM limits. The FAN MODE section switches between Auto, Normal, Boost, and Max, with quick access to uninstall and quit actions.

### Requirements

- macOS 12.0+
- Apple Silicon Mac
- Xcode Command Line Tools:

```bash
xcode-select --install
```

### Build

```bash
chmod +x build.sh
./build.sh
```

The app bundle is generated at:

```bash
build/FanControl.app
```

Run the daily schedule policy tests:

```bash
swiftc -module-cache-path build/TestModuleCache \
  FanControl/FanSchedule.swift Tests/FanSchedulePolicyTests.swift \
  -o build/FanSchedulePolicyTests
./build/FanSchedulePolicyTests
```

### Install Helper

Manual fan control requires the privileged helper:

```bash
sudo ./install-helper.sh
```

The packaged DMG installs the app, helper, and LaunchDaemon together.

### Package DMG

```bash
chmod +x package-dmg.sh
./package-dmg.sh 1.0.5
# Optional: pass the export directory as the second argument
./package-dmg.sh 1.0.5 /Users/your-name/Downloads
```

The script creates a minimal installer DMG with only:

- `/Applications/FanControl.app`
- `/Library/PrivilegedHelperTools/com.local.fancontrol.helper`
- `/Library/LaunchDaemons/com.local.fancontrol.helper.plist`

### Project Layout

```text
FanControl/
├── AppDelegate.swift
├── FanControlHelper.swift
├── FanSchedule.swift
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
Tests/FanSchedulePolicyTests.swift
```

### Notes

- Apple does not provide a public fan-control API for third-party macOS apps.
- Apple Silicon fan control depends on SMC keys and a privileged helper.
- Use at your own risk.
