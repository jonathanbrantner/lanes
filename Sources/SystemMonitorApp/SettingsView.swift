import SwiftUI
import SystemMonitorCore

/// Settings: one page with short sub tabs (Items, Display, General, Updates, Help). The panel is an
/// NSPopover that resizes to its content, so each tab stays short and long material is folded.
struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var settings: Settings
    @ObservedObject var loginItem: LoginItem
    @ObservedObject private var updater = Updater.shared
    let back: () -> Void

    @State private var tab: Tab = .items
    @State private var showUpdateDetails = false
    @State private var updatesOpen = false
    @State private var showCalibrate = false
    @State private var openSections: Set<String> = []
    @State private var openTerms: Set<String> = []
    @State private var accuracy: [AccuracyLine]?
    @State private var accuracyFailed = false
    @State private var calibrationText = ""
    @State private var calibrationRefused = false

    /// Settings sub tabs, each short. The most used one comes first.
    private enum Tab: String, CaseIterable, Identifiable {
        case items = "Items", display = "Display", general = "General", updates = "Updates", more = "Help"
        var id: String { rawValue }
    }

    var body: some View {
        mainPage.controlSize(.small)
    }

    /// Five short names in a segmented control; if they do not fit (a narrow panel or larger text), a menu instead.
    private var tabPicker: some View {
        ViewThatFits(in: .horizontal) {
            Picker("Settings section", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            HStack {
                Picker("Settings section", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Main page

    private var mainPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Settings", action: back)
            tabPicker
            switch tab {
            case .items: itemsTab
            case .display: displayTab
            case .general: generalTab
            case .updates: updatesTab
            case .more: moreTab
            }
        }
    }

    // MARK: Items

    @ViewBuilder private var itemsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            // What to show: one row per item, two icon buttons (menu bar, panel).
            HStack(spacing: 4) {
                Spacer()
                Image(systemName: "menubar.rectangle").frame(width: 26).help("Show in the menu bar")
                Image(systemName: "square.grid.2x2").frame(width: 26).help("Show in the panel")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.trailing, Theme.cardPadding)
            SettingsGroup {
                ForEach(MonitorItem.allCases) { item in
                    SettingsRow(title: item.title, symbol: item.symbol, color: item.color) {
                        HStack(spacing: 4) {
                            IconToggle(symbol: "menubar.rectangle", label: "\(item.title) in the menu bar",
                                       isOn: settings.menuBarBinding(item))
                            IconToggle(symbol: "square.grid.2x2", label: "\(item.title) in the panel",
                                       isOn: settings.panelBinding(item))
                        }
                    }
                    if item != MonitorItem.allCases.last { Divider() }
                }
            }

            // Only useful with more than one external drive.
            if monitor.connectedExternalLabels.count > 1 {
                SectionHeader("Include these drives")
                SettingsGroup {
                    ForEach(monitor.connectedExternalLabels, id: \.self) { label in
                        SettingsRow(title: label) {
                            Toggle("Include \(label)", isOn: settings.driveBinding(label)).toggleStyle(.checkbox).labelsHidden()
                        }
                    }
                }
            }

        }
    }

    // MARK: Display

    @ViewBuilder private var displayTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup {
                SettingsRow(title: "Temperatures") {
                    Picker("Temperatures", selection: temperatureMode) {
                        Text("Off").tag(0)
                        Text("°C").tag(1)
                        Text("°F").tag(2)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if monitor.logitechStatus.hasPrefix("open failed") {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        WarningText("Mouse blocked: allow Lanes under Input Monitoring.")
                        Button("Open Input Monitoring settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                        }
                    }
                    .padding(.bottom, 8)
                }
                Divider()
                SettingsRow(title: "Panel") {
                    Picker("Panel", selection: $settings.panelList) {
                        Text("Grid").tag(false)
                        Text("Rows").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Divider()
                SettingsRow(title: "Menu bar") {
                    Picker("Menu bar", selection: $settings.menuBarIcons) {
                        Text("Names").tag(false)
                        Text("Icons").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }

        }
    }

    // MARK: General

    @ViewBuilder private var generalTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup {
                SettingsRow(title: "Update every") {
                    Picker("Update every", selection: $settings.updateInterval) {
                        ForEach(Settings.intervals, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Divider()
                SettingsRow(title: "Start at login") {
                    Toggle("Start at login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                        .toggleStyle(.checkbox).labelsHidden()
                }
                if loginItem.needsApproval {
                    Text("macOS needs your approval first.").font(Theme.caption).foregroundStyle(.secondary)
                    Button("Open Login Items settings") { loginItem.openSystemSettings() }.padding(.bottom, 8)
                }
                if loginItem.error != nil {
                    WarningText("Could not change Start at login. Try again, or add Lanes under Login Items in System Settings.", color: .red)
                        .padding(.bottom, 8)
                }
            }

        }
    }

    // MARK: Updates

    @ViewBuilder private var updatesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup {
                // The whole block folds into this one row: name, state, and the switch.
                HStack(spacing: 8) {
                    Button { updatesOpen.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").font(Theme.captionBold).foregroundStyle(.secondary)
                                .rotationEffect(.degrees(updatesOpen ? 90 : 0)).frame(width: 12).accessibilityHidden(true)
                            Text("Updates")
                            Text(updateHeaderStatus).font(Theme.caption).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Updates, \(updateHeaderStatus)")
                    .accessibilityValue(updatesOpen ? "Expanded" : "Collapsed")
                    Toggle("Check for updates automatically", isOn: $settings.checkForUpdates)
                        .toggleStyle(.checkbox).labelsHidden()
                        .disabled(updater.hardDisabled)
                        .help("Check for updates automatically")
                }
                if updatesOpen {
                    Text(updateSummary).font(Theme.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !updater.hardDisabled {
                        updateDetailsToggle
                        if showUpdateDetails {
                            Text(updateDisclaimer).font(Theme.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
                        }
                    } else {
                        Spacer().frame(height: 8)
                    }
                    Divider()
                    SettingsRow(title: "Version \(updater.currentVersionText)") {
                        updateStatus
                    }
                    if let result = updateResult {
                        Text(result).font(Theme.caption).foregroundStyle(.secondary).padding(.bottom, 8)
                    }
                }
            }
        }
    }

    /// What the folded row says: on or off, and the version.
    private var updateHeaderStatus: String {
        if updater.hardDisabled { return "off in this copy" }
        return "\(settings.checkForUpdates ? "on" : "off"), v\(updater.currentVersionText)"
    }

    /// "Check now" at the right of the version row, with the result in words under it.
    @ViewBuilder private var updateStatus: some View {
        if !(settings.checkForUpdates && !updater.hardDisabled) {
            Text("Off").foregroundStyle(.secondary)
        } else if case .checking = updater.state {
            Text("Checking...").foregroundStyle(.secondary)
        } else {
            Button("Check now") { updater.startCheck(manual: true) }
        }
    }

    /// "What does this send?" opens the full text. Not remembered: it is a thing to read once.
    private var updateDetailsToggle: some View {
        Button { showUpdateDetails.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right").font(Theme.captionBold)
                    .rotationEffect(.degrees(showUpdateDetails ? 90 : 0)).accessibilityHidden(true)
                Text("What does this send?")
                Spacer(minLength: 0)
            }
            .font(Theme.caption).foregroundStyle(.secondary)
            .frame(minHeight: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("What does this send?")
        .accessibilityValue(showUpdateDetails ? "Expanded" : "Collapsed")
    }

    /// The one line that is always visible.
    private var updateSummary: String {
        if updater.hardDisabled { return "Updates are switched off in this copy of Lanes. It makes no outside connection at all." }
        if !settings.checkForUpdates { return "Lanes is not connecting to anything." }
        return "Lanes only contacts GitHub to look for new versions. Turn this off for no connection at all."
    }

    /// What the update check does and does not do. Kept true by Updater.swift and the Net session in it.
    private var updateDisclaimer: String {
        return """
            Lanes goes online only to ask GitHub if a newer version exists. The request says "Lanes-updater" and nothing else: \
            no identifiers, no usage data, nothing about you or your Mac, and no other server is contacted. \
            Nothing installs until you press Install. When this is off, Lanes makes no outside connection at all.
            """
    }

    private var updateResult: String? {
        switch updater.state {
        case _ where !settings.checkForUpdates || updater.hardDisabled: nil
        case .upToDate: "Lanes is up to date."
        case .available(let info): "Version \(info.version.description) is available. Install it from the panel."
        case .failed(let message): message
        default: nil
        }
    }

    /// One control for "show temperatures" and the unit: 0 = off, 1 = °C, 2 = °F.
    private var temperatureMode: Binding<Int> {
        Binding(
            get: { settings.showTemperatures ? (settings.useFahrenheit ? 2 : 1) : 0 },
            set: { mode in
                settings.showTemperatures = mode != 0
                if mode != 0 { settings.useFahrenheit = mode == 2 }
            })
    }

    // MARK: More (chip, accuracy, definitions)

    private var moreTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup {
                SettingsRow(title: "Chip") {
                    Picker("Chip", selection: $settings.chipOverride) {
                        Text("Automatic (\(ChipFamily.detect().shortTitle))").tag(ChipFamily?.none)
                        ForEach(ChipFamily.allCases) { chip in Text(chip.shortTitle).tag(ChipFamily?.some(chip)) }
                    }
                    .pickerStyle(.menu).labelsHidden().fixedSize()
                }
                Text("Sensors differ per chip. Change it only if temperatures are missing.")
                    .font(Theme.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
                Divider()
                accuracySection
            }
            SectionHeader("What the words mean")
            ForEach(Self.glossary, id: \.title) { section in
                SettingsGroup {
                    foldRow(section.title, count: section.terms.count, isOpen: openSections.contains(section.title)) {
                        toggle(&openSections, section.title)
                    }
                    if openSections.contains(section.title) {
                        ForEach(section.terms, id: \.term) { t in
                            Divider()
                            termRow(t)
                        }
                    }
                }
            }
        }
    }

    private func toggle(_ set: inout Set<String>, _ key: String) {
        if set.contains(key) { set.remove(key) } else { set.insert(key) }
    }

    private func foldRow(_ title: String, count: Int, isOpen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(Theme.captionBold).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12).accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 8)
                Text("\(count)").font(Theme.caption).foregroundStyle(.secondary)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
    }

    /// One term on one line. Its sentence shows when tapped (or read aloud by VoiceOver as the value).
    private func termRow(_ t: GlossaryTerm) -> some View {
        let open = openTerms.contains(t.term)
        return VStack(alignment: .leading, spacing: 2) {
            Button { toggle(&openTerms, t.term) } label: {
                HStack(spacing: 6) {
                    Circle().fill(t.color ?? .clear).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(t.term)
                    Spacer(minLength: 8)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(Theme.captionBold)
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .frame(minHeight: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t.term)
            .accessibilityValue(t.text)
            if open {
                Text(t.text).font(Theme.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 13).padding(.bottom, 8)
            }
        }
    }

    struct GlossaryTerm { let term: String; let text: String; let color: Color? }
    struct GlossarySection { let title: String; let terms: [GlossaryTerm] }

    /// The same definitions as before, one sentence each, in three groups.
    static let glossary: [GlossarySection] = [
        GlossarySection(title: "Memory", terms: [
            GlossaryTerm(term: "App Memory", text: "Memory used by the apps you run and their helpers.", color: .blue),
            GlossaryTerm(term: "Wired", text: "Memory the system must keep in RAM. It cannot be compressed or swapped out.", color: .orange),
            GlossaryTerm(term: "Compressed", text: "Memory macOS squeezed to make room: slower than normal memory, faster than swap.", color: .purple),
            GlossaryTerm(term: "Other", text: "Counted as used but not in the three above, such as purgeable and kernel-reserved pages.", color: .gray),
            GlossaryTerm(term: "Cached files", text: "File data kept in RAM for speed. Not counted as used; macOS frees it when apps need space.", color: nil),
            GlossaryTerm(term: "Swap used", text: "Memory moved to the SSD because RAM is full. A lot of swap makes the Mac slower.", color: nil),
            GlossaryTerm(term: "Pressure", text: "How hard macOS works to find free memory. \"Under pressure\" means heavy compressing or swapping.", color: nil),
        ]),
        GlossarySection(title: "Temperatures", terms: [
            GlossaryTerm(term: "CPU / GPU temp", text: "Average of that chip's sensors. Memory temperature only shows on chips that have a memory sensor.", color: .red),
            GlossaryTerm(term: "Avg temp", text: "Average of the CPU, GPU, memory (if available) and SSD temperatures.", color: .red),
            GlossaryTerm(term: "Fan", text: "Current fan speed in revolutions per minute.", color: nil),
            GlossaryTerm(term: "Warm / Throttling", text: "macOS's own heat level. Throttling means it is slowing the Mac down to cool off.", color: .orange),
        ]),
        GlossarySection(title: "Other", terms: [
            GlossaryTerm(term: "Cores", text: "One of your processor's workers. The CPU page groups them as Efficiency (light tasks) and Performance or Super (heavy tasks), with one temperature per group.", color: .indigo),
            GlossaryTerm(term: "GPU sensors", text: "macOS gives no per-GPU-core numbers, so Lanes shows Renderer and Tiler load and the GPU's temperature sensors (S1, S2 ...). Sensors are not cores.", color: .purple),
            GlossaryTerm(term: "Network", text: "Download (blue) and upload (orange) per connection. Wi-Fi and Ethernet only; VPN and internal links are not counted twice.", color: .cyan),
            GlossaryTerm(term: "Drive corner", text: "Free space on the drive. It turns into a red SMART warning if macOS reports the drive as failing.", color: nil),
            GlossaryTerm(term: "Batteries", text: "Your Mac's battery and connected Bluetooth devices that report one. The menu bar shows the lowest level.", color: .pink),
        ]),
    ]

    // MARK: Check accuracy

    /// Compares Lanes' memory numbers with `vm_stat` on this Mac, so a Mac that looks off can be checked.
    private var accuracySection: some View {
        let calibrateOpen = showCalibrate || settings.memoryCalibration != 0 || calibrationRefused
        return VStack(alignment: .leading, spacing: 4) {
            SettingsRow(title: "Memory accuracy") {
                Button("Check now") { runAccuracyCheck() }
            }
            Text("Compares the memory numbers with macOS's own vm_stat. Activity Monitor uses the same counters.")
                .font(Theme.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let lines = accuracy {
                ForEach(lines, id: \.name) { line in
                    HStack {
                        Image(systemName: line.isOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(line.isOK ? .green : .orange).accessibilityHidden(true)
                        Text(line.name)
                        Spacer()
                        Text(String(format: "%.2f vs %.2f GB  (%.2f%%)", line.lanesGB, line.referenceGB, line.differencePercent))
                            .font(Theme.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            } else if accuracyFailed {
                Text("Could not run the check.").font(Theme.caption).foregroundStyle(.secondary)
            }
            Button { showCalibrate.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right").font(Theme.captionBold)
                        .rotationEffect(.degrees(calibrateOpen ? 90 : 0)).accessibilityHidden(true)
                    Text("Calibrate to Activity Monitor")
                    Spacer(minLength: 0)
                }
                .font(Theme.caption).foregroundStyle(.secondary).frame(minHeight: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(calibrateOpen ? "Expanded" : "Collapsed")
            if calibrateOpen {
                HStack(spacing: 6) {
                    Text("Activity Monitor says").font(Theme.caption)
                    TextField("GB", text: $calibrationText).frame(width: 56).textFieldStyle(.roundedBorder)
                    Button("Calibrate") { calibrate() }.disabled(Double(calibrationText.replacingOccurrences(of: ",", with: ".")) == nil)
                    if settings.memoryCalibration != 0 { Button("Reset") { settings.memoryCalibration = 0 } }
                }
                if settings.memoryCalibration != 0 {
                    Text(String(format: "Memory used is adjusted by %+.2f GB for this Mac.", Double(settings.memoryCalibration) / 1_073_741_824))
                        .font(Theme.caption).foregroundStyle(.secondary)
                }
                if calibrationRefused {
                    WarningText("That is too far from Lanes' number to be a calibration.")
                }
            }
        }
        .padding(.bottom, 8)
    }

    /// Makes Lanes' Memory used equal the number typed from Activity Monitor, for this Mac.
    private func calibrate() {
        guard let ram = monitor.ram, let gb = Double(calibrationText.replacingOccurrences(of: ",", with: ".")),
              let offset = ram.calibration(forActivityMonitorGB: gb) else { calibrationRefused = true; return }
        calibrationRefused = false
        settings.memoryCalibration = offset
        calibrationText = ""
    }

    private func runAccuracyCheck() {
        guard let ram = monitor.ram?.withCalibration(0) else { accuracyFailed = true; return }
        accuracyFailed = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AccuracyCheck.run(snapshot: ram)
            DispatchQueue.main.async {
                accuracy = result
                accuracyFailed = result == nil
            }
        }
    }

    // MARK: Pieces

    private func header(_ title: String, action: @escaping () -> Void) -> some View {
        HStack {
            Button(action: action) { Label("Back", systemImage: "chevron.left") }
                .buttonStyle(.borderless)
            Spacer()
            Text(title).font(.headline)
            Spacer()
            Color.clear.frame(width: 50, height: 1)
        }
    }
}

// MARK: - Settings building blocks

/// A rounded group of rows, like System Settings.
private struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, Theme.cardPadding)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

/// One row, at least 30 pt tall (grows if the text wraps): optional icon, title, then the control at the right.
private struct SettingsRow<Control: View>: View {
    let title: String
    var symbol: String?
    var color: Color = .secondary
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(color).frame(width: 18) }
            Text(title)
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 30)
    }
}

private struct SectionHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        GroupTitle(text)
            .padding(.top, 2)
    }
}

/// A small icon button that is lit when on.
private struct IconToggle: View {
    let symbol: String
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            // On is a light accent fill with a thin accent edge, off is a plain box with a faint hairline,
            // so the state does not depend on the tint alone.
            Image(systemName: symbol).font(.system(size: 12))
                .foregroundStyle(isOn ? Color.accentColor : Color.primary.opacity(0.6))
                .frame(width: 28, height: 24)
                .background(isOn ? Color.accentColor.opacity(0.18) : Color.clear,
                            in: RoundedRectangle(cornerRadius: Theme.boxRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.boxRadius)
                        .strokeBorder(isOn ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.15), lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: Theme.boxRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "on" : "off")
    }
}

/// A short warning: a colored icon, then text in the normal text color (colored text fails 4.5:1).
private struct WarningText: View {
    let text: String
    var color: Color = .orange
    init(_ text: String, color: Color = .orange) { self.text = text; self.color = color }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color).accessibilityHidden(true)
            Text(text).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.caption)
    }
}
