import Foundation
import CPower

/// One reading on the sensors page.
public struct SensorReading: Equatable {
    public enum Kind: Int, CaseIterable { case temperature, fan, power, voltage, current }

    public let kind: Kind
    public let name: String
    public let value: Double

    public init(kind: Kind, name: String, value: Double) {
        self.kind = kind
        self.name = name
        self.value = value
    }

    /// Real temperature sensors belong on the Temperatures page; everything else (fans, W, V, A) is
    /// a power-side reading and goes to the Power page.
    public var isTemperature: Bool { kind == .temperature }

    public var unit: String {
        switch kind {
        case .temperature: "°C"
        case .fan: "rpm"
        case .power: "W"
        case .voltage: "V"
        case .current: "A"
        }
    }
}

/// Every temperature, fan, power, voltage and current reading this Mac offers without admin rights:
/// the IOHID temperature sensors and the SMC keys. The SMC key list (about 2000 keys) is scanned once
/// to find the keys that hold a plausible number; after that each read touches only those.
public final class SensorsCollector {
    private var keys: [(key: String, kind: SensorReading.Kind)]?

    public init() {}

    /// Pure and testable: which kind of reading an SMC key holds, from its first letter.
    public static func kind(forKey key: String) -> SensorReading.Kind? {
        switch key.first {
        case "T": .temperature
        case "F": key.hasSuffix("Ac") || key.hasSuffix("Mn") || key.hasSuffix("Mx") || key.hasSuffix("Tg") ? .fan : nil
        case "P": .power
        case "V": .voltage
        case "I": .current
        default: nil
        }
    }

    /// Plain-language names for the keys that are known; others keep the raw 4-letter key.
    public static func friendlyName(forKey key: String, kind: SensorReading.Kind? = nil) -> String {
        if let name = knownKeys[key] { return name }
        // Unknown keys stay recognisable: "Power PD0R" instead of a bare "PD0R".
        guard let kind else { return key }
        let label: String
        switch kind {
        case .temperature: label = "Temperature"
        case .fan: label = "Fan"
        case .power: label = "Power"
        case .voltage: label = "Voltage"
        case .current: label = "Current"
        }
        return "\(label) \(key)"
    }

    private static let knownKeys: [String: String] = [
        "PSTR": "System power", "PDTR": "Power adapter in", "PHPC": "Processor package power",
        "F0Ac": "Fan speed", "F0Mn": "Fan minimum", "F0Mx": "Fan maximum", "F0Tg": "Fan target",
    ]

    /// True for readings with a plain-language name (the others are raw keys the summary leaves out).
    public static func isKnown(_ name: String) -> Bool { knownKeys.values.contains(name) }

    /// "PMU tdie4" -> "Chip die sensor 4", "NAND CH0" -> "SSD (NAND)".
    public static func friendlyName(forHID name: String) -> String {
        if name.hasPrefix("NAND") { return "SSD (NAND)" }
        // "PMU tdie4" -> "Chip die 4", "PMU2 tdie4" -> "Chip 2 die 4", "PMU tdev1" -> "Device 1".
        let chip = name.hasPrefix("PMU2") ? "Chip 2 " : (name.hasPrefix("PMU") ? "Chip " : "")
        if let range = name.range(of: "tdie") { return chip + "die " + name[range.upperBound...] }
        if let range = name.range(of: "tdev") { return (chip.isEmpty ? "" : chip) + "device " + name[range.upperBound...] }
        if name.hasSuffix("tcal") { return "Calibration sensor" }
        return name
    }

    /// Plausible values only: a temperature between -20 and 150 degrees and so on, so keys that hold
    /// something else are left out.
    public static func isPlausible(_ value: Double, kind: SensorReading.Kind) -> Bool {
        guard value.isFinite else { return false }
        switch kind {
        case .temperature: return value > -20 && value < 150
        case .fan: return value >= 0 && value < 20000
        case .power: return value >= 0 && value < 1000
        case .voltage: return value >= 0 && value < 100
        case .current: return value >= 0 && value < 200
        }
    }

    /// Finds the keys that hold a plausible number (the slow part, about 2000 SMC reads). Safe to call
    /// early and repeatedly: it only does the work once, so the first page open has nothing left to scan.
    public func warmUp() {
        guard keys == nil, lanes_smc_open() == 1 else { return }
        keys = SMCKeys.all().compactMap { key in
            guard let kind = Self.kind(forKey: key) else { return nil }
            var v = 0.0
            var type = [CChar](repeating: 0, count: 5)
            guard lanes_smc_read_number(key, &v, &type) == 1, Self.isPlausible(v, kind: kind) else { return nil }
            return (key, kind)
        }
    }

    public func read() -> [SensorReading] {
        var out: [SensorReading] = []
        guard lanes_smc_open() == 1 else { return hidReadings() }
        warmUp()
        for (key, kind) in keys ?? [] {
            var v = 0.0
            var type = [CChar](repeating: 0, count: 5)
            guard lanes_smc_read_number(key, &v, &type) == 1, Self.isPlausible(v, kind: kind) else { continue }
            out.append(SensorReading(kind: kind, name: Self.friendlyName(forKey: key, kind: kind), value: v))
        }
        return hidReadings() + out
    }

    private func hidReadings() -> [SensorReading] {
        var sensors = [lanes_temp_sensor](repeating: lanes_temp_sensor(), count: 128)
        let n = Int(lanes_hid_temps_read(&sensors, 128))
        return (0..<max(n, 0)).compactMap { i in
            let name = withUnsafePointer(to: &sensors[i].name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) }
            }
            guard Self.isPlausible(sensors[i].celsius, kind: .temperature) else { return nil }
            return SensorReading(kind: .temperature, name: Self.friendlyName(forHID: name), value: sensors[i].celsius)
        }
    }

    /// The readings that belong on the Temperatures page: temperatures only.
    public static func temperatureReadings(_ readings: [SensorReading]) -> [SensorReading] {
        readings.filter(\.isTemperature)
    }

    /// The readings that belong on the Power page, grouped by what they measure and in a fixed order
    /// (power, voltage, current, fans). Empty groups are left out.
    public static func powerGroups(_ readings: [SensorReading]) -> [(title: String, readings: [SensorReading])] {
        let order: [(SensorReading.Kind, String)] = [(.power, "Power (W)"), (.voltage, "Voltage (V)"),
                                                      (.current, "Current (A)"), (.fan, "Fans (rpm)")]
        return order.compactMap { kind, title in
            let group = readings.filter { $0.kind == kind }
            return group.isEmpty ? nil : (title, group)
        }
    }

    /// Average, highest and count of the readings whose name starts with `prefix` (the many chip sensors
    /// are shown as one line instead of hundreds).
    public static func summary(_ readings: [SensorReading], kind: SensorReading.Kind, namePrefix: String)
        -> (average: Double, maximum: Double, count: Int)? {
        let values = readings.filter { $0.kind == kind && $0.name.contains(namePrefix) }.map(\.value)
        guard let top = values.max() else { return nil }
        return (values.reduce(0, +) / Double(values.count), top, values.count)
    }
}
