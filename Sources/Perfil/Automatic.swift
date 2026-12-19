import Foundation

public struct AppRule: Codable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public var profile: Profile

    public init(id: String, name: String, profile: Profile) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.name = name
        self.profile = profile
    }

    private enum CodingKeys: String, CodingKey { case id, name, profile }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try values.decode(String.self, forKey: .profile)
        guard let profile = Profile(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .profile, in: values, debugDescription: "Perfil desconocido: \(raw)"
            )
        }
        try self.init(id: values.decode(String.self, forKey: .id),
                      name: values.decode(String.self, forKey: .name),
                      profile: profile)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(profile.rawValue, forKey: .profile)
    }
}

public enum Automatic {
    /// Usar la misma clave para crear reglas y para identificar las apps en ejecución.
    public static func key(bundleID: String?, executable: String?, name: String) -> String {
        func clean(_ value: String?) -> String {
            (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        func filename(_ value: String) -> String {
            String(value.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? "")
        }

        let label = clean(name)
        let binary = filename(clean(executable))
        // Wine puede publicar el mismo identificador de paquete para varios juegos.
        if label.hasSuffix(".exe") { return "exe:" + filename(label) }
        if binary.hasSuffix(".exe") { return "exe:" + binary }
        let bundle = clean(bundleID)
        if !bundle.isEmpty { return bundle }
        if !binary.isEmpty { return "executable:" + binary }
        return label.isEmpty ? "" : "name:" + label
    }

    public static func resolve(front: String?, running: Set<String>,
                               rules: [AppRule], fallback: Profile) -> Profile {
        match(front: front, running: running, rules: rules)?.profile ?? fallback
    }

    public static func match(front: String?, running: Set<String>, rules: [AppRule]) -> AppRule? {
        // Un cambio de foco durante el juego no debe renegociar la señal de video.
        if let game = rules.first(where: { $0.profile == .juego && !$0.id.isEmpty && running.contains($0.id) }) {
            return game
        }
        // Wine puede omitir el nombre del .exe al cambiar el foco.
        if let wine = rules.first(where: { $0.id.hasPrefix("exe:") && running.contains($0.id) }) {
            return wine
        }
        guard let front, !front.isEmpty else { return nil }
        return rules.first(where: { $0.id == front })
    }
}
