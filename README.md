# Mac Keep Awake

A small native macOS menu bar utility that keeps your MacBook awake with the lid closed. It is useful for long-running tasks such as Codex or other coding agents, downloads, builds, and renders.

一个原生 macOS 菜单栏合盖防休眠工具。后台下载、AI 编程、编译等任务均可使用。

## Features / 功能

- Keep the system awake with the lid closed, including on battery power.
- Turn the setting on or off from the menu bar after a one-time administrator setup.
- Use the current Wi-Fi connection and the normal macOS reconnection behavior.
- Choose an unlimited session, a preset duration, or a custom timer (in minutes).
- Restore sleep when macOS reports high or critical thermal pressure, depending on the selected protection level.
- Suspend the keep-awake session on battery at 10% or below. It can resume when battery power is available again, provided the timer and thermal protection have not ended the session.
- Launch the menu bar utility at login and remember the selected settings.

The utility operates independently of Codex; quitting a specific application does not stop an active session.

## Build and install

Requirements: a Mac running macOS 13 or later, Xcode Command Line Tools, and a local administrator account. The implementation was developed on Apple Silicon; the build targets the architecture of the Mac running the script.

From the repository directory:

```bash
xcode-select --install  # if Command Line Tools are missing
./scripts/build.sh     # compile the two executables
./scripts/install.sh   # build and install; requests administrator authorization once
```

The source release builds locally. No third-party libraries, installer package, or download service is required.

After installation, click **合盖** in the macOS menu bar. New installations start with sleep prevention disabled. Select **开启防休眠** to start.

### Menu bar / 菜单栏

| Menu item | Meaning |
| --- | --- |
| 开启防休眠 | Enable keep-awake mode |
| 关闭防休眠 | Disable keep-awake mode |
| 定时关闭 | Choose preset or custom timer, or unlimited |
| 温度保护 | Restore sleep on high or critical thermal pressure |
| 退出菜单栏（保持当前设置） | Hide the menu bar app while the helper continues applying the current setting |

Changing the timer during an active session restarts the countdown. A timer or thermal cutoff ends the current session; turn it on again manually when needed.

**Wi-Fi:** the utility does not select a specific SSID, alter network preferences, or send keepalive traffic. Since the system stays awake, macOS can continue using its existing connection. If that connection fails, macOS handles reconnection according to its Wi-Fi settings. A mobile hotspot can still disconnect for reasons outside the Mac.

## How it works / 工作原理

`caffeinate` prevents idle sleep, but closing a MacBook lid can trigger a separate system sleep event. This utility manages the system-wide sleep setting through macOS's built-in power management tool:

```bash
pmset -a disablesleep 1
pmset -a disablesleep 0
```

The native Swift/AppKit menu bar app writes a small settings file with a session ID, timeout, and thermal limit. A root-owned LaunchDaemon reads the settings every five seconds and when the file changes. It checks the current macOS thermal state using `ProcessInfo.thermalState`, battery state, and the timer before applying the power setting.

On a timer or protection cutoff while the physical lid is closed, the helper also calls `pmset sleepnow` after restoring normal sleep. This covers the case where merely clearing the sleep-disable flag does not cause a new lid event.

The administrator setup grants no general-purpose passwordless sudo commands. The root helper is installed in a root-owned directory; the current account can edit only its settings file. It cannot provide shell commands to the helper. The separate status file is written by the helper and read by the menu.

To inspect the current system flag and helper events:

```bash
pmset -g | grep SleepDisabled
log show --last 1h --predicate 'subsystem == "com.local.macoskeepawake.helper"'
```

## Testing and limits

```bash
./scripts/test.sh
```

The decision checks exercise timer expiry, thermal cutoffs, low battery, stopped-session latching, and sleep-request transitions.

Development and release testing used an Apple Silicon Mac running macOS 26.5.1. The original implementation passed these physical checks:

- approximately two minutes with the lid closed and Wi-Fi connected;
- a further one-minute timed session, with 19 successful HTTPS checks;
- timer expiry restored normal sleep settings.

The source-release build, installation, and uninstall were tested on actual hardware, including menu app launch, password-free enable and disable, and automatic timer expiry.

An additional physical test on battery power verified the explicit sleep request in the installed development build, which uses the same timer-to-sleep transition as the released helper:

- With the lid closed, a 30-second timer ran while HTTPS checks continued to succeed over the existing Wi-Fi connection.
- At expiry, the helper restored normal sleep, requested `pmset sleepnow`, and logged that the request was accepted.
- The macOS power log recorded `Entering Sleep state due to 'Software Sleep'`, followed by a wake from Deep Idle when the lid was opened 143 seconds later.

Thermal pressure was simulated in the decision tests. Other macOS versions and Mac models have not been tested.

Sleep prevention is a global macOS setting. Run only one tool that manages `SleepDisabled` at a time. When disabling or uninstalling Mac Keep Awake, the setting is restored to normal sleep. Keep a working MacBook ventilated while its lid is closed.

## Uninstall

```bash
./scripts/uninstall.sh
```

This restores normal sleep, removes the background helper and login agent, and deletes the installed app and settings.

## Source layout

- `Sources/Menu.swift` — menu bar and user controls
- `Sources/Shared.swift` — settings, status, and safety decisions
- `Sources/Helper.swift` — privileged power-management helper
- `scripts/` — source build, install, uninstall, and decision checks

## License

MIT.
