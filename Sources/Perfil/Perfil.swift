public enum Profile: String, CaseIterable {
    case diario, trabajo, ahorro, fluido, juego
}

public struct Mode: Equatable, CustomStringConvertible {
    public let width: Int, height: Int, scale: Int, hz: Int
    public init(_ width: Int, _ height: Int, _ scale: Int, _ hz: Int) {
        self.width = width; self.height = height; self.scale = scale; self.hz = hz
    }
    public var description: String {
        "\(width) × \(height) \(scale == 2 ? "HiDPI" : "sin HiDPI") · \(hz) Hz"
    }
    public static let desktop = Mode(2560,1440,2,60)
    public static let eco = Mode(1920,1080,2,60)
    public static let smooth = Mode(2560,1440,1,75)
    public static let play = Mode(1920,1080,1,120)
}

private extension Mode {
    // Mantener los productos de dimensiones dentro del rango de Int de 64 bits.
    var valid: Bool {
        let dimension = 1...Int(Int32.max)
        return dimension.contains(width) && dimension.contains(height)
            && (1...2).contains(scale) && hz > 0
    }

    var pixelWidth: Int { width * scale }
}

/// Perfiles calculados una vez con los modos anunciados para una pantalla.
/// La referencia es el escritorio original, incluso después de cambiar de perfil.
public struct ProfileCatalog {
    private var targets: [Profile: Mode] = [:]

    public init(modes: [Mode], baseline original: Mode, knownPanel: Bool = false) {
        // Al reabrir con un perfil del panel probado, ofrecer también el escritorio nítido.
        let preset = [Mode.eco, .smooth, .play].contains(original)
        let baseline: Mode = knownPanel && preset && modes.contains(.desktop) ? .desktop : original
        guard baseline.valid else { return }
        let compatible = modes.filter {
            $0.valid && $0.width * baseline.height == baseline.width * $0.height
                && $0.pixelWidth <= baseline.pixelWidth
        }
        let sameSize = compatible.filter { $0.width == baseline.width }
        let desktop = sameSize.filter { $0.scale == baseline.scale }
        // Para volver con seguridad, hace falta la misma geometría a 60 Hz o menos.
        guard let daily = desktop.filter({ $0.hz <= 60 }).max(by: { $0.hz < $1.hz }) else { return }
        targets[.diario] = daily

        func workRank(_ mode: Mode) -> (Int, Int, Int) {
            let priority = mode.hz == 100 ? 0 : (mode.hz == 120 ? 1 : 2)
            return (priority, abs(mode.hz - 100), mode.hz)
        }
        targets[.trabajo] = desktop.filter { (61...144).contains($0.hz) }
            .min { workRank($0) < workRank($1) } ?? daily

        // Cerca del 75 % del tamaño lógico, sin perder la densidad del escritorio.
        func savingRank(_ mode: Mode) -> (Int, Int, Int) {
            (-mode.hz, abs(4 * mode.width - 3 * baseline.width), -mode.width)
        }
        targets[.ahorro] = compatible.filter {
            $0.scale == baseline.scale && $0.width < baseline.width && $0.hz <= 60
                && min($0.width, $0.height) >= 600 && $0.width * 2 >= baseline.width
        }.min { savingRank($0) < savingRank($1) }

        func smoothRank(_ mode: Mode) -> (Int, Int, Int) {
            (abs(mode.hz - 75), -mode.scale, mode.hz)
        }
        targets[.fluido] = sameSize.filter { (72...100).contains($0.hz) }
            .min { smoothRank($0) < smoothRank($1) }

        // Con píxeles y frecuencia idénticos, evitar duplicados con poco espacio lógico.
        func gameRank(_ mode: Mode) -> (Int, Int, Int, Int, Int) {
            (abs(mode.hz - 120), mode.width == baseline.width ? 0 : 1,
             -mode.pixelWidth, -mode.width, mode.hz)
        }
        targets[.juego] = compatible.filter { (100...240).contains($0.hz) }
            .min { gameRank($0) < gameRank($1) }
    }

    /// Devuelve solo el modo propio del perfil, si existe.
    public func target(_ p: Profile) -> Mode? { targets[p] }

    /// La protección conserva el ahorro explícito y evita frecuencias altas.
    public func choose(_ p: Profile, limited: Bool) -> Mode? {
        if limited && p != .ahorro { return target(.diario) }
        return target(p) ?? target(.diario)
    }
}

// Baja en seguida al entrar en batería/ahorro o presión térmica seria.
// Al volver a la red exige estabilidad, sin alternar constantemente de modo.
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
