import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var fanManager: FanManager!
    var eventMonitor: Any?
    private let workspaceNotifications = NSWorkspace.shared.notificationCenter

    func applicationDidFinishLaunching(_ notification: Notification) {
        fanManager = FanManager()

        popover = NSPopover()
        popover.contentSize = NSSize(width: 340, height: 520)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverContentView(fanManager: fanManager)
        )

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            updateMenuBar(button)
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, let button = self.statusItem.button else { return }
            self.updateMenuBar(button)
        }

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if let p = self?.popover, p.isShown { p.performClose(nil) }
        }

        workspaceNotifications.addObserver(self,
            selector: #selector(handleSleepNotification(_:)),
            name: NSWorkspace.willSleepNotification,
            object: nil)
        workspaceNotifications.addObserver(self,
            selector: #selector(handleWakeNotification(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil)
        workspaceNotifications.addObserver(self,
            selector: #selector(handleSleepNotification(_:)),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil)
        workspaceNotifications.addObserver(self,
            selector: #selector(handleWakeNotification(_:)),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil)
        NotificationCenter.default.addObserver(self,
            selector: #selector(handleClockChangeNotification(_:)),
            name: NSNotification.Name.NSSystemClockDidChange,
            object: nil)
        NotificationCenter.default.addObserver(self,
            selector: #selector(handleClockChangeNotification(_:)),
            name: NSNotification.Name.NSSystemTimeZoneDidChange,
            object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        fanManager?.restoreAutoBeforeQuit()
        if let m = eventMonitor { NSEvent.removeMonitor(m) }
        workspaceNotifications.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    func updateMenuBar(_ button: NSStatusBarButton) {
        let isManual = fanManager.fans.contains(where: { $0.isManual })
        let temp = fanManager.thermal.cpuTemp

        // Fan icon — use template image so macOS handles the base color,
        // then tint blue if manual mode
        let fanImage = NSImage(systemSymbolName: "fan.fill",
                               accessibilityDescription: "Fan Control")
        if isManual {
            let config = NSImage.SymbolConfiguration(paletteColors: [
                NSColor(red: 0.039, green: 0.518, blue: 1.0, alpha: 1.0) // #0A84FF
            ])
            button.image = fanImage?.withSymbolConfiguration(config)
        } else {
            fanImage?.isTemplate = true
            button.image = fanImage
        }
        button.imagePosition = .imageLeading

        // Temperature text with color
        let tempString: String
        let tempColor: NSColor

        if temp > 0 {
            tempString = " \(Int(temp))℃"
            tempColor = colorForTemp(temp)
        } else {
            tempString = " --℃"
            tempColor = NSColor.systemGray
        }

        button.attributedTitle = NSAttributedString(
            string: tempString,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: tempColor
            ]
        )
    }

    private func colorForTemp(_ temp: Double) -> NSColor {
        switch temp {
        case ..<55:
            return NSColor.systemGreen
        case 55..<70:
            return NSColor.systemYellow
        case 70..<85:
            return NSColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1.0) // deep orange #FF9500
        default:
            return NSColor.systemRed
        }
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = statusItem.button {
            fanManager.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func handleSleepNotification(_ notification: Notification) {
        fanManager.prepareForSleep()
        if let button = statusItem.button {
            updateMenuBar(button)
        }
    }

    @objc private func handleWakeNotification(_ notification: Notification) {
        fanManager.restoreAfterWake()
        if let button = statusItem.button {
            updateMenuBar(button)
        }
    }

    @objc private func handleClockChangeNotification(_ notification: Notification) {
        fanManager.reconcileScheduleAfterClockChange()
    }
}
