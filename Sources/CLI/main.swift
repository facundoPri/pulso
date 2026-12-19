import CoreGraphics
import Darwin
import Foundation
import Panel
import Perfil

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

func identify() throws -> CGDirectDisplayID {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
          Int(count) < ids.count else {
        throw Problem("No se pudieron enumerar todas las pantallas.")
    }
    let external = ids.prefix(Int(count)).filter {
        CGDisplayIsBuiltin($0) == 0 && CGDisplayIsActive($0) != 0
    }
    guard external.count == 1, let id = external.first, CGDisplayIsInMirrorSet(id) == 0 else {
        throw Problem("Se necesita una sola pantalla externa activa en modo extendido.")
    }
    return id
}

func descriptor(_ cg: CGDisplayMode) -> Mode? {
    guard cg.width > 0, cg.height > 0, cg.refreshRate.isFinite, cg.refreshRate >= 1 else { return nil }
    let scale = cg.pixelWidth / cg.width
    guard (1...2).contains(scale), cg.width * scale == cg.pixelWidth, cg.height * scale == cg.pixelHeight else { return nil }
    return Mode(cg.width, cg.height, scale, Int(cg.refreshRate.rounded()))
}

struct Monitor {
    let id: CGDirectDisplayID
    let modes: [CGDisplayMode]

    init() throws {
        id = try identify()
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let all = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
        modes = all.filter { $0.isUsableForDesktopGUI() }
    }

    func catalog(baseline: Mode) -> ProfileCatalog {
        ProfileCatalog(modes: modes.compactMap(descriptor), baseline: baseline)
    }

    func current() throws -> CGDisplayMode {
        guard try identify() == id, let mode = CGDisplayCopyDisplayMode(id) else {
            throw Problem("La pantalla externa cambió o se desconectó.")
        }
        return mode
    }

    func set(_ mode: CGDisplayMode, replacing expected: Int32) throws {
        guard try current().ioDisplayModeID == expected else {
            throw Problem("Cambió el modo de pantalla. Se detiene el seguimiento.")
        }
        guard CGDisplaySetDisplayMode(id, mode, nil) == .success else {
            throw Problem("macOS rechazó el modo solicitado.")
        }
        Thread.sleep(forTimeInterval: 2)
        guard try current().ioDisplayModeID == mode.ioDisplayModeID else {
            throw Problem("No se pudo confirmar el cambio de modo.")
        }
    }
}

struct Environment {
    let source = PanelPower()
    let low = ProcessInfo.processInfo.isLowPowerModeEnabled
    let thermal = ProcessInfo.processInfo.thermalState.rawValue
    var ac: Bool { source == 1 }
    var status: String {
        let e = source == 1 ? "corriente" : (source == 0 ? "batería" : "fuente desconocida")
        let t = [0: "nominal", 1: "moderada", 2: "seria", 3: "crítica"][thermal] ?? "desconocida"
        return "Energía: \(e) · Presión térmica de la Mac: \(t) · Bajo consumo: \(low ? "sí" : "no")"
    }
}

func label(_ value: Int32) -> String {
    [0: "Off", 1: "Normal", 2: "Fast", 3: "Faster", -4: "control USB no disponible para esta pantalla"][value] ?? "sin lectura USB"
}

func report(_ monitor: Monitor) throws {
    let env = Environment()
    let current = try monitor.current()
    print(env.status)
    var previous: Int32 = -1
    let value = PanelResponse(-1, -1, &previous)
    print("Respuesta del panel: \(label(value))")
    guard let baseline = descriptor(current) else {
        print("Pantalla externa · \(current.width) × \(current.height) · Sin escala o frecuencia compatible con los perfiles.")
        return
    }
    print("Pantalla externa · \(baseline)")
    let catalog = monitor.catalog(baseline: baseline)
    let limited = !env.ac || env.low || env.thermal >= 2
    for profile in Profile.allCases {
        let target = catalog.target(profile)
        let chosen = catalog.choose(profile, limited: limited)
        var note = ""
        if chosen != nil && target == nil {
            note = " (sin modo propio, se usa diario)"
        } else if limited && chosen != target {
            note = " (limitado por energía o temperatura)"
        }
        print("  \(profile.rawValue) → \(chosen?.description ?? "sin modo compatible")\(note)")
    }
}

func response(_ target: Int32, monitor: Monitor) throws {
    var previous: Int32 = -1
    let baseline = PanelResponse(-1, -1, &previous)
    guard baseline != -4 else { throw Problem("El control USB de respuesta no está disponible para esta pantalla.") }
    guard (0...3).contains(baseline) else { throw Problem("No se pudo leer el valor inicial por USB.") }
    if baseline == target { print("Confirmado: \(label(target))."); return }
    Thread.sleep(forTimeInterval: 0.35)
    _ = try monitor.current()
    let actual = PanelResponse(target, baseline, &previous)
    guard actual == target else {
        throw Problem("No se confirmó el valor solicitado. Consultá el estado de nuevo. Valor inicial: \(label(baseline)).")
    }
    print("Tiempo de respuesta verificado por USB: \(label(baseline)) → \(label(actual))")
}

func follow(_ profile: Profile, monitor: Monitor) throws {
    let start = try monitor.current()
    guard let baseline = descriptor(start) else {
        throw Problem("No se pudo identificar la escala o frecuencia del modo inicial.")
    }
    let catalog = monitor.catalog(baseline: baseline)
    if catalog.target(profile) == nil, catalog.target(.diario) != nil {
        print("La conexión no ofrece un modo propio para \(profile.rawValue). Se usará diario.")
    }
    var stop = false
    var owned = start.ioDisplayModeID
    let signals = [SIGINT, SIGTERM, SIGHUP].map { sig -> DispatchSourceSignal in
        signal(sig, SIG_IGN)
        let item = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        item.setEventHandler { stop = true }
        item.resume()
        return item
    }
    defer {
        for item in signals { item.cancel() }
        if owned != start.ioDisplayModeID, let current = try? monitor.current(), current.ioDisplayModeID == owned {
            do {
                try monitor.set(start, replacing: owned)
                print("Escritorio inicial restaurado.")
            } catch { print(error) }
        }
    }
    print("Perfil \(profile.rawValue). Ctrl+C para salir y volver al escritorio inicial.")
    var state = GuardState()
    var last: Mode?
    while !stop {
        let current = try monitor.current()
        guard current.ioDisplayModeID == owned else {
            throw Problem("Otro ajuste cambió el modo. Se detiene el seguimiento.")
        }
        let env = Environment()
        let limited = state.limited(ac: env.ac, low: env.low, thermal: env.thermal,
                                    now: ProcessInfo.processInfo.systemUptime)
        guard let requested = catalog.choose(profile, limited: limited) else {
            throw Problem("Este perfil no tiene un modo compatible en la conexión actual.")
        }
        if descriptor(current) != requested {
            let selected = requested == baseline ? start : monitor.modes.first { descriptor($0) == requested }
            guard let selected else { throw Problem("Modo no disponible.") }
            try monitor.set(selected, replacing: owned)
            owned = selected.ioDisplayModeID
        }
        if requested != last {
            print("\(env.status)\nModo verificado: \(requested)")
            last = requested
            fflush(stdout)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 4))
    }
}

let args = Array(CommandLine.arguments.dropFirst())
do {
    switch args.first ?? "estado" {
    case "estado" where args.count <= 1:
        try report(Monitor())
    case "respuesta":
        guard args.count == 2, let value = ["normal": 1, "fast": 2, "faster": 3][args[1]] else {
            throw Problem("Elegí normal, fast o faster.")
        }
        try response(Int32(value), monitor: Monitor())
    case "seguir":
        guard args.count == 2, let profile = Profile(rawValue: args[1]) else {
            throw Problem("Elegí diario, trabajo, ahorro, fluido o juego.")
        }
        try follow(profile, monitor: Monitor())
    default:
        throw Problem("Usá pulso-cli estado, pulso-cli seguir PERFIL o pulso-cli respuesta NIVEL.")
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
