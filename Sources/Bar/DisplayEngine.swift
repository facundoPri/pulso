import AppKit
import ColorSync
import CoreGraphics
import Perfil

struct ExternalScreen: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
    let supportsUSB: Bool
}

@MainActor
final class DisplayEngine {
    private(set) var screens: [ExternalScreen] = []
    private(set) var selected: ExternalScreen?
    private var preferred: String?
    private var ambiguousID: CGDirectDisplayID?
    private var needsChoice = false
    private var catalog: [CGDisplayMode] = []
    private var original: CGDisplayMode?
    private var expected: CGDisplayMode?
    private var switching = false
    private var authorized: [String: Mode] = [:]

    private func authorize() {
        if let preferred, let baseline { authorized[preferred] = baseline }
        suspended = false
        errorText = nil
    }

    var connected: Bool { selected != nil }
    var baseline: Mode? { original.flatMap(describe) }
    var modified: Bool { original?.ioDisplayModeID != expected?.ioDisplayModeID }
    private(set) var current: Mode?
    private(set) var modes: [Mode] = []
    private(set) var suspended = false
    private(set) var errorText: String?

    // El número de pantalla puede cambiar al reconectar. No persistimos identificadores.
    private func identity(_ id: CGDirectDisplayID) -> String {
        if let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(id)"
    }

    private func eligible(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsBuiltin(id) == 0 && CGDisplayIsInMirrorSet(id) == 0 &&
        CGDisplayIsAsleep(id) == 0 && CGDisplayIsActive(id) != 0 &&
        CGDisplayVendorNumber(id) != 0 && CGDisplayModelNumber(id) != 0
    }

    private func availableScreens() -> [ExternalScreen] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        let online = ids.prefix(Int(count))
        let compatible = online.filter {
            CGDisplayVendorNumber($0) == 0x1e6d && [0x5bee, 0x5bbf, 0x5bc0].contains(CGDisplayModelNumber($0))
        }
        return NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = (screen.deviceDescription[key] as? NSNumber)?.uint32Value,
                  online.contains(id), eligible(id) else { return nil }
            // CoreGraphics no expone un indicador público universal de monitor virtual.
            let name = screen.localizedName
            guard !name.localizedCaseInsensitiveContains("virtual") else { return nil }
            return ExternalScreen(id: id, name: name.isEmpty ? "Pantalla \(id)" : name,
                                  supportsUSB: compatible.count == 1 && compatible.first == id)
        }
    }

    private func describe(_ mode: CGDisplayMode) -> Mode? {
        guard mode.width > 0, mode.height > 0, mode.refreshRate.isFinite, mode.refreshRate > 0 else { return nil }
        let scale = mode.pixelWidth / mode.width
        guard (1...2).contains(scale), mode.width * scale == mode.pixelWidth,
              mode.height * scale == mode.pixelHeight else { return nil }
        return Mode(mode.width, mode.height, scale, Int(mode.refreshRate.rounded()))
    }

    func scan() {
        guard !switching else { return }
        screens = availableScreens()
        let candidate: ExternalScreen?
        if let preferred {
            let matches = screens.filter { identity($0.id) == preferred }
            // Con dos monitores de igual identidad, no pasar al otro al desenchufar uno.
            if matches.count > 1, ambiguousID == nil {
                ambiguousID = selected?.id
                needsChoice = ambiguousID == nil
            }
            if let ambiguousID {
                candidate = matches.first { $0.id == ambiguousID }
            } else {
                candidate = !needsChoice && matches.count == 1 ? matches.first : nil
            }
        } else {
            if screens.count > 1 { needsChoice = true }
            candidate = needsChoice ? nil : screens.first
        }
        guard let candidate, let live = CGDisplayCopyDisplayMode(candidate.id) else {
            selected = nil
            original = nil
            expected = nil
            current = nil
            catalog = []
            modes = []
            suspended = !screens.isEmpty
            errorText = suspended ? "Elegí una pantalla externa para continuar." : nil
            return
        }
        load(candidate, live: live, explicit: false)
    }

    func select(_ id: CGDirectDisplayID) {
        guard !switching else { return }
        scan()
        guard screens.contains(where: { $0.id == id }) else { return }
        if selected?.id != id && modified {
            restore()
            guard !modified else { return }
        }
        guard let screen = screens.first(where: { $0.id == id }), eligible(id),
              let live = CGDisplayCopyDisplayMode(id) else { scan(); return }
        load(screen, live: live, explicit: true)
    }

    private func load(_ screen: ExternalScreen, live: CGDisplayMode, explicit: Bool) {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let all = CGDisplayCopyAllDisplayModes(screen.id, options) as? [CGDisplayMode] ?? []
        catalog = all.filter { $0.isUsableForDesktopGUI() }
        modes = catalog.compactMap(describe)
        current = describe(live)
        let newDisplay = selected?.id != screen.id
        selected = screen
        preferred = identity(screen.id)
        if newDisplay || expected?.ioDisplayModeID != live.ioDisplayModeID {
            // Un cambio externo pasa a ser el nuevo punto de partida, incluso al salir.
            original = live
            expected = live
            let knownDesktop = screen.supportsUSB && current == .desktop
            let accepted = current != nil && authorized[identity(screen.id)] == current
            suspended = !newDisplay || (!knownDesktop && !accepted)
            errorText = suspended ? "Activá las reglas o elegí un perfil." : nil
        }
        if explicit {
            needsChoice = false
            ambiguousID = screens.contains { $0.id != screen.id && identity($0.id) == preferred } ? screen.id : nil
            authorize()
        }
    }

    func apply(_ mode: Mode, userInitiated: Bool) {
        guard !switching, let id = selected?.id,
              userInitiated || (!suspended && current != mode) else { return }
        guard eligible(id), identity(id) == preferred, let live = CGDisplayCopyDisplayMode(id),
              live.ioDisplayModeID == expected?.ioDisplayModeID else {
            scan()
            return
        }
        if userInitiated {
            authorize()
        }
        guard current != mode else { return }
        let target = baseline == mode ? original : catalog.first { describe($0) == mode }
        guard let target else {
            suspended = true
            errorText = "La pantalla no ofrece ese modo en la conexión actual."
            return
        }
        change(id, to: target)
    }

    func restore() {
        guard !switching, modified else { return }
        scan()
        guard modified, let id = selected?.id, let original else { return }
        change(id, to: original)
    }

    private func change(_ id: CGDirectDisplayID, to target: CGDisplayMode) {
        guard eligible(id), identity(id) == preferred, let live = CGDisplayCopyDisplayMode(id),
              live.ioDisplayModeID == expected?.ioDisplayModeID else { scan(); return }
        switching = true
        defer { switching = false }
        guard CGDisplaySetDisplayMode(id, target, nil) == .success else {
            suspended = true
            errorText = "macOS rechazó el cambio de modo."
            return
        }
        expected = target
        current = describe(target)
        errorText = nil
    }
}
