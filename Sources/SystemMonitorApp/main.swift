import AppKit
import SwiftUI
import Combine
import SystemMonitorCore

// Plain AppKit entry point: no SwiftUI App scene, so no stray windows and SwiftUI is only
// loaded when the panel is opened.
// Hidden mode for the README: render the UI with demo data to PNG files and exit.
if let dir = ProcessInfo.processInfo.environment["LANES_SCREENSHOT_DIR"] {
    MainActor.assumeIsolated { ScreenshotMode.run(outputDir: dir) }
    exit(0)
}

let appDelegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = appDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)

/// Owns the menu bar item and the popover that hangs from it. The popover's SwiftUI content
/// is created when it opens and thrown away when it closes, so a closed Lanes keeps no view
/// tree in memory and does no layout work. Only the small icon is updated.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only: no Dock icon.
        NSApplication.shared.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageOnly
        }
        statusItem = item
        updateIcon()

        popover.behavior = .transient   // closes when you click elsewhere
        popover.delegate = self

        // One state publish per tick -> one icon check. The icon image is cached, so this is
        // a string comparison unless a number actually changed.
        monitor.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIcon() }
            .store(in: &cancellables)
        monitor.settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIcon() }
            .store(in: &cancellables)

        Updater.shared.start(settings: monitor.settings, panelOpen: { [weak self] in self?.popover.isShown ?? false })

        // Testing aids for scripts/measure.sh, all off unless set:
        // LANES_OPEN=main|cpu|memory|... opens the panel on that page at launch without a click,
        // LANES_PIN=1 keeps it open when another app takes focus, LANES_CLOSE_AFTER=5 closes it
        // again after that many seconds, LANES_TIMING=1 prints launch and panel open times.
        let env = ProcessInfo.processInfo.environment
        if env["LANES_PIN"] != nil { popover.behavior = .applicationDefined }
        if env["LANES_TIMING"] != nil { printTiming("launch_ms", sinceUptime: processStart()) }
        if let page = env["LANES_OPEN"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.monitor.settings.openDetail = MonitorItem.allCases.first { "\($0)" == page }
                let start = ProcessInfo.processInfo.systemUptime
                self.togglePopover(nil)
                if env["LANES_TIMING"] != nil {
                    DispatchQueue.main.async { self.printTiming("open_ms", sinceUptime: start) }
                }
                if let after = env["LANES_CLOSE_AFTER"].flatMap(Double.init) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + after) { self.popover.performClose(nil) }
                }
            }
        }
    }

    private func printTiming(_ name: String, sinceUptime start: TimeInterval) {
        let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
        FileHandle.standardError.write(Data(String(format: "%@ %.1f\n", name, ms).utf8))
    }

    /// When this process started, on the `systemUptime` clock.
    private func processStart() -> TimeInterval {
        var info = rusage_info_v2()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0) }
        }
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(info.ri_proc_start_abstime) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let cells = monitor.iconCells()
        let image = IconRenderer.image(cells: cells)
        if button.image !== image { button.image = image }
        // The icon is a picture, so VoiceOver needs the numbers as words.
        let spoken = cells.isEmpty ? "Lanes" : "Lanes, " + cells.map(\.spoken).filter { !$0.isEmpty }.joined(separator: ", ")
        if button.accessibilityLabel() != spoken { button.setAccessibilityLabel(spoken) }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            let host = NSHostingController(rootView: PanelView(monitor: monitor, metrics: .forScreen(button.window?.screen)))
            host.sizingOptions = [.preferredContentSize]   // popover follows the content's size
            popover.contentViewController = host
            NSApplication.shared.activate(ignoringOtherApps: true)
            // Anchor on the drawn icon itself, centred inside the button, so the arrow points
            // at the middle of the icon whatever padding AppKit adds around it.
            let iconWidth = button.image?.size.width ?? button.bounds.width
            let anchor = NSRect(x: (button.bounds.width - iconWidth) / 2, y: 0,
                                width: iconWidth, height: button.bounds.height)
            if ProcessInfo.processInfo.environment["LANES_DEBUG"] != nil {
                FileHandle.standardError.write(
                    "button \(button.bounds) image \(button.image?.size ?? .zero) anchor \(anchor) alignmentRect \(button.alignmentRectInsets)\n"
                        .data(using: .utf8)!)
            }
            popover.show(relativeTo: anchor, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil   // frees the SwiftUI view tree
        monitor.settings.openDetail = nil     // next time the panel opens on the tiles; stops core sampling
        // Hand the pages the panel used back to macOS instead of keeping them for later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { _ = malloc_zone_pressure_relief(nil, 0) }
    }
}
