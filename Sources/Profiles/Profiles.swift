import Foundation

public enum Profile: Hashable, CaseIterable, RawRepresentable, Codable {
    case daily, work, eco, smooth, gaming
    case custom(UUID)

    /// User profiles belong to a display and are listed separately.
    public static let allCases: [Profile] = [.daily, .work, .eco, .smooth, .gaming]

    public var rawValue: String {
        switch self {
        case .daily: return "daily"
        case .work: return "work"
        case .eco: return "eco"
        case .smooth: return "smooth"
        case .gaming: return "gaming"
        case .custom(let id): return "custom:\(id.uuidString)"
        }
    }

    public var label: String {
        if case .custom = self { return "Custom" }
        return rawValue.capitalized
    }

    public init?(rawValue: String) {
        // Previous releases stored the original Spanish names in user defaults and app rules.
        switch rawValue {
        case "daily", "diario": self = .daily
        case "work", "trabajo": self = .work
        case "eco", "ahorro": self = .eco
        case "smooth", "fluido": self = .smooth
        case "gaming", "juego": self = .gaming
        default:
            let prefix = "custom:"
            guard rawValue.hasPrefix(prefix),
                  let id = UUID(uuidString: String(rawValue.dropFirst(prefix.count))) else { return nil }
            self = .custom(id)
        }
    }
}

public struct Mode: Hashable, Codable, CustomStringConvertible {
    public let width: Int, height: Int, scale: Int, hz: Int
    public init(_ width: Int, _ height: Int, _ scale: Int, _ hz: Int) {
        self.width = width; self.height = height; self.scale = scale; self.hz = hz
    }
    public var description: String {
        "\(width) × \(height) \(scale == 2 ? "HiDPI" : "Standard") · \(hz) Hz"
    }
    public static let desktop = Mode(2560,1440,2,60)
    public static let eco = Mode(1920,1080,2,60)
    public static let smooth = Mode(2560,1440,1,75)
    public static let play = Mode(1920,1080,1,120)
}

private extension Mode {
    // Keep dimension products within the range of a 64-bit Int.
    var valid: Bool {
        let dimension = 1...Int(Int32.max)
        return dimension.contains(width) && dimension.contains(height)
            && (1...2).contains(scale) && hz > 0
    }

    var pixelWidth: Int { width * scale }
}

public struct CustomProfile: Codable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let screenKey: String
    public let mode: Mode

    public init(id: UUID = UUID(), name: String, screenKey: String, mode: Mode) {
        self.id = id
        self.name = name
        self.screenKey = screenKey
        self.mode = mode
    }

    public static func validName(_ proposed: String, existing: [CustomProfile],
                                 excluding id: UUID? = nil) -> String? {
        let name = proposed.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 32,
              proposed.rangeOfCharacter(from: .controlCharacters) == nil,
              proposed.rangeOfCharacter(from: .newlines) == nil else { return nil }
        func matches(_ other: String) -> Bool {
            name.caseInsensitiveCompare(other) == .orderedSame
        }
        guard !Profile.allCases.contains(where: { matches($0.label) }),
              !existing.contains(where: { $0.id != id && matches($0.name) }) else { return nil }
        return name
    }
}

/// Build once from the modes reported for a display. The reference desktop
/// stays fixed while switching profiles.
public struct ProfileCatalog {
    private var targets: [Profile: Mode] = [:]

    /// Recognize the original set of desktop presets from the available modes alone.
    public static func hasDesktopPresets(_ modes: [Mode]) -> Bool {
        [Mode.desktop, .play, .smooth, .eco].allSatisfy(modes.contains)
    }

    public init(modes: [Mode], baseline original: Mode, knownPanel: Bool = false,
                custom: [CustomProfile] = [], screenKey: String? = nil) {
        // Keep the original HiDPI desktop available when reopening from a known preset.
        let preset = [Mode.eco, .smooth, .play].contains(original)
        let baseline: Mode = knownPanel && preset && modes.contains(.desktop) ? .desktop : original
        guard baseline.valid else { return }
        let compatible = modes.filter {
            $0.valid && $0.width * baseline.height == baseline.width * $0.height
                && $0.pixelWidth <= baseline.pixelWidth
        }
        let sameSize = compatible.filter { $0.width == baseline.width }
        let desktop = sameSize.filter { $0.scale == baseline.scale }
        // Require a safe way back to the same desktop geometry at 60 Hz or less.
        guard let daily = desktop.filter({ $0.hz <= 60 }).max(by: { $0.hz < $1.hz }) else { return }
        targets[.daily] = daily

        func workRank(_ mode: Mode) -> (Int, Int, Int) {
            let priority = mode.hz == 100 ? 0 : (mode.hz == 120 ? 1 : 2)
            return (priority, abs(mode.hz - 100), mode.hz)
        }
        targets[.work] = desktop.filter { (61...144).contains($0.hz) }
            .min { workRank($0) < workRank($1) } ?? daily

        // Aim for 75% of the logical width while keeping the original pixel density.
        func savingRank(_ mode: Mode) -> (Int, Int, Int) {
            (-mode.hz, abs(4 * mode.width - 3 * baseline.width), -mode.width)
        }
        targets[.eco] = compatible.filter {
            $0.scale == baseline.scale && $0.width < baseline.width && $0.hz <= 60
                && min($0.width, $0.height) >= 600 && $0.width * 2 >= baseline.width
        }.min { savingRank($0) < savingRank($1) }

        func smoothRank(_ mode: Mode) -> (Int, Int, Int) {
            (abs(mode.hz - 75), -mode.scale, mode.hz)
        }
        targets[.smooth] = sameSize.filter { (72...100).contains($0.hz) }
            .min { smoothRank($0) < smoothRank($1) }

        // Prefer more usable desktop space for equivalent pixel counts and rates.
        func gameRank(_ mode: Mode) -> (Int, Int, Int, Int, Int) {
            (abs(mode.hz - 120), mode.width == baseline.width ? 0 : 1,
             -mode.pixelWidth, -mode.width, mode.hz)
        }
        targets[.gaming] = compatible.filter { (100...240).contains($0.hz) }
            .min { gameRank($0) < gameRank($1) }

        // An explicit profile may exceed the current desktop size. Validate the
        // entire tuple against this display's modes, including the scale.
        if let screenKey, !screenKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !custom.isEmpty {
            let advertised = Set(modes.filter(\.valid))
            for item in custom where item.screenKey == screenKey && advertised.contains(item.mode) {
                targets[.custom(item.id)] = item.mode
            }
        }
    }

    /// Returns the actual target, or nil when this display cannot provide it.
    public func target(_ p: Profile) -> Mode? { targets[p] }

    /// Keep a low-rate custom mode or Eco while power or thermal protection is active.
    public func choose(_ p: Profile, limited: Bool) -> Mode? {
        guard let requested = target(p), !limited || requested.hz <= 60 else { return target(.daily) }
        return requested
    }
}

// Limit immediately on battery, low power or serious thermal pressure.
// Wait for stable conditions before raising the refresh rate again.
public struct GuardState {
    public init() {}
    private var stableSince: Double?
    private var waiting = false
    public mutating func limited(ac: Bool, low: Bool, thermal: Int, now: Double) -> Bool {
        if !ac || low || thermal >= 2 {
            waiting = true; stableSince = nil
        } else if waiting {
            if stableSince == nil { stableSince = now }
            if let start = stableSince, now - start >= 30 { waiting = false }
        }
        return waiting
    }
}
