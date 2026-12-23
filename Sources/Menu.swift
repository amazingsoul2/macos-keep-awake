import AppKit
import Foundation

final class KeepAwakeMenu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let statusRow = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let timerStatusRow = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let thermalStatusRow = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let enableRow = NSMenuItem(title: "开启防休眠", action: #selector(enable), keyEquivalent: "")
    private let disableRow = NSMenuItem(title: "关闭防休眠", action: #selector(disable), keyEquivalent: "")
    private let timerMenu = NSMenu()
    private let thermalMenu = NSMenu()
    private let timerChoices: [(Int, String)] = [(0, "不限时"), (15, "15 分钟"), (30, "30 分钟"),
                                                (60, "1 小时"), (120, "2 小时"), (240, "4 小时")]

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        for row in [statusRow, timerStatusRow, thermalStatusRow] {
            row.isEnabled = false
            menu.addItem(row)
        }
        menu.addItem(.separator())
        enableRow.target = self
        disableRow.target = self
        menu.addItem(enableRow)
        menu.addItem(disableRow)
        menu.addItem(.separator())

        timerMenu.autoenablesItems = false
        for (minutes, title) in timerChoices {
            let row = NSMenuItem(title: title, action: #selector(selectTimer(_:)), keyEquivalent: "")
            row.tag = minutes
            row.target = self
            timerMenu.addItem(row)
        }
        let custom = NSMenuItem(title: "自定义…", action: #selector(selectTimer(_:)), keyEquivalent: "")
        custom.tag = -1
        custom.target = self
        timerMenu.addItem(custom)
        let timerItem = NSMenuItem(title: "定时关闭", action: nil, keyEquivalent: "")
        timerItem.submenu = timerMenu
        menu.addItem(timerItem)

        thermalMenu.autoenablesItems = false
        for (limit, title) in [(2, "高温时关闭（推荐）"), (3, "严重过热时关闭")] {
            let row = NSMenuItem(title: title, action: #selector(selectThermal(_:)), keyEquivalent: "")
            row.tag = limit
            row.target = self
            thermalMenu.addItem(row)
        }
        let thermalItem = NSMenuItem(title: "温度保护", action: nil, keyEquivalent: "")
        thermalItem.submenu = thermalMenu
        menu.addItem(thermalItem)
        menu.addItem(.separator())

        let quitRow = NSMenuItem(title: "退出菜单栏（保持当前设置）", action: #selector(quit), keyEquivalent: "")
        quitRow.target = self
        menu.addItem(quitRow)
        statusItem.menu = menu
        refresh()
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(timerTick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
    }

    func menuWillOpen(_ menu: NSMenu) { refresh() }

    private func matchingStatus(_ settings: Settings) -> ServiceStatus? {
        guard let status = readStatus(), status.session == settings.session else { return nil }
        return status
    }

    private func requested(_ settings: Settings, status: ServiceStatus?) -> Bool {
        settings.enabled && status?.latched != true
            && (settings.deadline.map { $0 > Date().timeIntervalSince1970 } ?? true)
    }

    private func thermalText(_ thermal: Int) -> String {
        switch thermal {
        case 0: return "正常"
        case 1: return "略高"
        case 2: return "高温"
        case 3: return "严重过热"
        default: return "未知"
        }
    }

    private func remainingText(_ remaining: Double) -> String {
        let seconds = Int(max(0, remaining.rounded(.up)))
        let hours = seconds / 3600
        let minutes = (seconds / 60) % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60)
            : String(format: "%02d:%02d", minutes, seconds % 60)
    }

    private func refresh() {
        let allStatus = readStatus()
        thermalStatusRow.title = "温度状态：\(thermalText(allStatus?.thermal ?? -1))"

        guard let settings = try? readSettings() else {
            statusRow.title = "防休眠服务未配置"
            timerStatusRow.title = "定时：不可用"
            enableRow.isEnabled = false
            disableRow.isEnabled = false
            updateIcon(active: false)
            return
        }

        let status = matchingStatus(settings)
        let isRequested = requested(settings, status: status)
        let active = status?.active == true
        if let error = status?.error, !error.isEmpty {
            statusRow.title = "状态同步失败"
            statusRow.toolTip = error
        } else if !settings.enabled {
            statusRow.title = status?.active == true ? "正在关闭防休眠" : "防休眠已关闭"
        } else if status?.reason == .thermal {
            statusRow.title = "高温保护：已关闭防休眠"
        } else if status?.reason == .timer || !isRequested {
            statusRow.title = "定时结束：已关闭防休眠"
        } else if status?.reason == .battery {
            statusRow.title = "低电量保护：已暂停"
        } else {
            statusRow.title = active ? "防休眠已开启" : "正在开启防休眠"
        }

        if isRequested, let deadline = settings.deadline {
            timerStatusRow.title = "剩余时间：\(remainingText(deadline - Date().timeIntervalSince1970))"
        } else {
            timerStatusRow.title = settings.timerMinutes == 0 ? "定时：不限时" : "定时：\(settings.timerMinutes) 分钟"
        }

        enableRow.state = isRequested ? .on : .off
        disableRow.state = isRequested ? .off : .on
        enableRow.isEnabled = !isRequested
        disableRow.isEnabled = isRequested
        for row in timerMenu.items {
            row.state = row.tag == settings.timerMinutes ? .on : .off
            if row.tag == -1 {
                let isCustom = !timerChoices.contains { $0.0 == settings.timerMinutes }
                row.state = isCustom ? .on : .off
                row.title = isCustom ? "自定义（\(settings.timerMinutes) 分钟）…" : "自定义…"
            }
        }
        for row in thermalMenu.items {
            row.state = row.tag == settings.thermalLimit ? .on : .off
        }
        updateIcon(active: active)
    }

    private func updateIcon(active: Bool) {
        guard let button = statusItem.button else { return }
        let symbol = active ? "cup.and.saucer.fill" : "moon.zzz"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: statusRow.title)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.title = "合盖"
        button.toolTip = statusRow.title
    }

    @objc private func timerTick() { refresh() }

    private func edit(_ change: (inout Settings) -> Void) {
        do {
            var settings = try readSettings()
            change(&settings)
            try writeSettings(settings)
            refresh()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "设置失败"
        alert.informativeText = text
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func enable() { edit { $0.start() } }
    @objc private func disable() { edit { $0.stop() } }

    @objc private func selectTimer(_ sender: NSMenuItem) {
        var minutes = sender.tag
        if minutes == -1 {
            let alert = NSAlert()
            alert.messageText = "自定义定时关闭"
            alert.informativeText = "输入分钟数（1–10080）。如果防休眠已开启，将从现在重新计时。"
            let field = NSTextField(string: "60")
            field.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
            alert.accessoryView = field
            alert.addButton(withTitle: "确定")
            alert.addButton(withTitle: "取消")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard let custom = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), (1...10080).contains(custom) else {
                showError("请输入 1 到 10080 之间的整数分钟数。")
                return
            }
            minutes = custom
        }
        edit { settings in
            let running = requested(settings, status: matchingStatus(settings))
            settings.timerMinutes = minutes
            if running { settings.start() } else { settings.stop() }
        }
    }

    @objc private func selectThermal(_ sender: NSMenuItem) {
        edit { $0.thermalLimit = sender.tag }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct MenuApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = KeepAwakeMenu()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
