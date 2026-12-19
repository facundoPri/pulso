import Darwin
import Perfil

enum WineGames {
    // Estos procesos pueden seguir abiertos después de cerrar el juego.
    private static let helpers: Set<String> = [
        "conhost.exe", "explorer.exe", "plugplay.exe", "rpcss.exe", "services.exe",
        "steam.exe", "steamservice.exe", "steamwebhelper.exe", "svchost.exe",
        "tabtip.exe", "wineboot.exe", "winedevice.exe", "winemenubuilder.exe"
    ]

    static func running() -> Set<String> {
        // El kernel identifica al proceso como «wine». proc_name devuelve el .exe.
        // Consultamos solo al usuario actual, sin leer argumentos ni variables de entorno.
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        let stride = MemoryLayout<kinfo_proc>.stride
        for _ in 0..<2 {
            var size = 0
            guard sysctl(&query, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
            var records = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 16)
            size = records.count * stride
            let status = records.withUnsafeMutableBytes {
                sysctl(&query, 4, $0.baseAddress, &size, nil, 0)
            }
            if status != 0 && errno == ENOMEM { continue } // La lista creció entre lecturas.
            guard status == 0 else { return [] }

            var games = Set<String>()
            var buffer = [UInt8](repeating: 0, count: 64)
            for record in records.prefix(size / stride) {
                let process = record.kp_proc
                guard Int32(process.p_stat) != SZOMB,
                      withUnsafeBytes(of: process.p_comm, { $0.starts(with: "wine".utf8) })
                else { continue }
                let count = proc_name(process.p_pid, &buffer, UInt32(buffer.count))
                guard count > 0 else { continue }
                let name = String(decoding: buffer.prefix(Int(count)), as: UTF8.self).lowercased()
                guard name.hasSuffix(".exe"), !helpers.contains(name) else { continue }
                games.insert(Automatic.key(bundleID: nil, executable: name, name: name))
            }
            return games
        }
        return []
    }
}
