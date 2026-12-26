import SwiftUI
import SystemMonitorCore

/// Settings: one page with three short sub tabs (Items, General, Help). The panel is an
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
    @State private var accuracy: [AccuracyLine]?
    @State private var accuracyFailed = false
    @State private var calibrationText = ""
    @State private var calibrationRefused = false
    /// Titles of the Help groups that are folded away, comma separated, so the choice is remembered.
    @AppStorage("helpClosedGroups") private var closedHelpGroups = ""

    /// Settings sub tabs, each short. The most used one comes first.
    private enum Tab: String, CaseIterable, Identifiable {
        case items = "Items", general = "General", more = "Help"
        var id: String { rawValue }
    }

    var body: some View {
        mainPage.controlSize(.small)
    }

    /// Three short names in a segmented control; if they do not fit (a narrow panel or larger text), a menu instead.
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
            case .items:
                itemsTab
                SectionHeader("Display")
                displayTab
            case .general:
                generalTab
                updatesTab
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
                Image(systemName: "menubar.rectangle").frame(width: 28).help("Show in the menu bar")
                Image(systemName: "square.grid.2x2").frame(width: 28).help("Show in the panel")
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
                    if settings.checkForUpdates && !updater.hardDisabled {
                        SettingsRow(title: "Install updates automatically") {
                            Toggle("Install updates automatically", isOn: $settings.autoInstallUpdates)
                                .toggleStyle(.checkbox).labelsHidden()
                        }
                        Divider()
                    }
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
            Nothing installs until you press Install, unless you turn on automatic installing, which downloads the new version and restarts Lanes by itself while the panel is closed. When this is off, Lanes makes no outside connection at all.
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
            ForEach(Self.glossary, id: \.title) { section in
                glossaryGroup(section)
            }
            SectionHeader("About")
            aboutGroup
        }
    }

    /// One group of definitions under a title that folds it away or opens it again.
    @ViewBuilder private func glossaryGroup(_ section: GlossarySection) -> some View {
        let closed = Set(closedHelpGroups.split(separator: ",").map(String.init))
        let open = !closed.contains(section.title)
        Button {
            closedHelpGroups = closed.symmetricDifference([section.title]).sorted().joined(separator: ",")
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right").font(Theme.captionBold).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0)).accessibilityHidden(true)
                SectionHeader(section.title)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        if open {
            SettingsGroup {
                ForEach(Array(section.terms.enumerated()), id: \.element.term) { i, t in
                    if i > 0 { Divider() }
                    termRow(t)
                }
            }
        }
    }

    private static let repoURL = URL(string: "https://github.com/jonathanbrantner/lanes")!
    private static let issuesURL = URL(string: "https://github.com/jonathanbrantner/lanes/issues")!

    /// Version, license and two links. A link only opens when it is clicked, and it opens the user's browser;
    /// Lanes itself makes no request, so "off means no outside connection" stays true.
    private var aboutGroup: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsGroup {
                SettingsRow(title: "Lanes \(updater.currentVersionText)") {
                    Text("MIT license").font(Theme.caption).foregroundStyle(.secondary)
                }
                Divider()
                linkRow("Lanes on GitHub", Self.repoURL)
                Divider()
                linkRow("Report a problem", Self.issuesURL)
            }
            Text("Links open in your browser. Lanes itself sends nothing.")
                .font(Theme.caption).foregroundStyle(.secondary).padding(.leading, Theme.cardPadding)
        }
    }

    private func linkRow(_ title: String, _ url: URL) -> some View {
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 6) {
                Text(title)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right").font(Theme.captionBold).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("Opens in your browser")
        .help("Opens \(url.absoluteString) in your browser. Lanes itself makes no request.")
    }

    /// One term with its short definition under it, always visible. The longer text is a hover tooltip
    /// (and VoiceOver reads it as a hint).
    private func termRow(_ t: GlossaryTerm) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(t.color ?? .clear).frame(width: 7, height: 7).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(t.term).fontWeight(.semibold)
                Text(t.short).font(Theme.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(t.text)
        .help(t.text)
    }

    struct GlossaryTerm { let term: String; let short: String; let text: String; let color: Color? }
    struct GlossarySection { let title: String; let terms: [GlossaryTerm] }

    /// The same definitions as before, a short line each for the list and a longer tooltip, in three groups.
    static let glossary: [GlossarySection] = [
        GlossarySection(title: "Memory", terms: [
            GlossaryTerm(term: "App Memory", short: "Memory used by your apps and their helpers.", text: "Memory used by the apps you run and their helpers.", color: .blue),
            GlossaryTerm(term: "Wired", short: "Memory the system keeps in RAM, never swapped.", text: "Memory the system must keep in RAM. It cannot be compressed or swapped out.", color: .orange),
            GlossaryTerm(term: "Compressed", short: "Memory squeezed to make room, slower than normal.", text: "Memory macOS squeezed to make room: slower than normal memory, faster than swap.", color: .purple),
            GlossaryTerm(term: "Other", short: "Used memory not in the three above.", text: "Counted as used but not in the three above, such as purgeable and kernel-reserved pages.", color: .gray),
            GlossaryTerm(term: "Cached files", short: "File data kept in RAM for speed.", text: "File data kept in RAM for speed. Not counted as used; macOS frees it when apps need space.", color: nil),
            GlossaryTerm(term: "Swap used", short: "Memory moved to the SSD because RAM is full.", text: "Memory moved to the SSD because RAM is full. A lot of swap makes the Mac slower.", color: nil),
            GlossaryTerm(term: "Pressure", short: "How hard macOS works to free memory.", text: "How hard macOS works to find free memory. \"Under pressure\" means heavy compressing or swapping.", color: nil),
        ]),
        GlossarySection(title: "Temperatures", terms: [
            GlossaryTerm(term: "CPU / GPU temp", short: "Average of that chip's sensors.", text: "Average of that chip's sensors. Memory temperature only shows on chips that have a memory sensor.", color: .red),
            GlossaryTerm(term: "Avg temp", short: "Average of CPU, GPU, memory and SSD.", text: "Average of the CPU, GPU, memory (if available) and SSD temperatures.", color: .red),
            GlossaryTerm(term: "Fan", short: "Current fan speed in RPM.", text: "Current fan speed in revolutions per minute.", color: nil),
            GlossaryTerm(term: "Warm / Throttling", short: "macOS heat level; throttling slows the Mac.", text: "macOS's own heat level. Throttling means it is slowing the Mac down to cool off.", color: .orange),
        ]),
        GlossarySection(title: "Other", terms: [
            GlossaryTerm(term: "Cores", short: "Your processor's workers, grouped by task weight.", text: "One of your processor's workers. The CPU page groups them as Efficiency (light tasks) and Performance or Super (heavy tasks), with one temperature per group.", color: .indigo),
            GlossaryTerm(term: "GPU sensors", short: "Renderer and Tiler load plus temperature sensors.", text: "macOS gives no per-GPU-core numbers, so Lanes shows Renderer and Tiler load and the GPU's temperature sensors (S1, S2 ...). Sensors are not cores.", color: .purple),
            GlossaryTerm(term: "Network", short: "Download and upload on Wi-Fi and Ethernet.", text: "Download (blue) and upload (orange) per connection. Wi-Fi and Ethernet only; VPN and internal links are not counted twice.", color: .cyan),
            GlossaryTerm(term: "Drive corner", short: "Free space, or a red SMART warning.", text: "Free space on the drive. It turns into a red SMART warning if macOS reports the drive as failing.", color: nil),
            GlossaryTerm(term: "Batteries", short: "Your Mac and Bluetooth devices that report one.", text: "Your Mac's battery and connected Bluetooth devices that report one. The menu bar shows the lowest level.", color: .pink),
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
