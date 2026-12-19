import AppKit
import ColorSync
import CoreGraphics
import Profiles

struct ExternalScreen: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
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
    private(set) var settling = false
    private var authorized: [String: Mode] = [:]

    private func authorize() {
        if let preferred, let baseline { authorized[preferred] = baseline }
        suspended = false
        errorText = nil
    }

    var connected: Bool { selected != nil }

    // Prefer a stable identity over the transient CoreGraphics display number.
    var screenKey: String? {
        guard let selected, let preferred else { return nil }
        // Identical monitors occasionally report the same UUID. Keep their settings separate.
        return ambiguousID == nil ? preferred : "\(preferred)-display-\(selected.id)"
    }
    var baseline: Mode? { original.flatMap(describe) }
    var modified: Bool { original?.ioDisplayModeID != expected?.ioDisplayModeID }
    private(set) var current: Mode?
    private(set) var modes: [Mode] = []
    private(set) var suspended = false
    private(set) var errorText: String?

    private func identity(_ id: CGDirectDisplayID) -> String {
        if let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        let serial = CGDisplaySerialNumber(id)
        let unique = serial == 0 ? "display-\(id)" : "serial-\(serial)"
        return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(unique)"
    }

    private func eligible(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsBuiltin(id) == 0 && CGDisplayIsInMirrorSet(id) == 0 &&
        CGDisplayIsAsleep(id) == 0 && CGDisplayIsActive(id) != 0 &&
        CGDisplayVendorNumber(id) != 0 && CGDisplayModelNumber(id) != 0
    }

    private func availableScreens() -> [ExternalScreen] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
              Int(count) < ids.count else { return [] }
        let online = ids.prefix(Int(count))
        return NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = (screen.deviceDescription[key] as? NSNumber)?.uint32Value,
                  online.contains(id), eligible(id) else { return nil }
            // CoreGraphics has no public, universal flag for virtual displays.
            let name = screen.localizedName
            guard !name.localizedCaseInsensitiveContains("virtual") else { return nil }
            return ExternalScreen(id: id, name: name.isEmpty ? "Display \(id)" : name)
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
        settling = false
        screens = availableScreens()
        let candidate: ExternalScreen?
        if let preferred {
            let matches = screens.filter { identity($0.id) == preferred }
            // If two monitors share an identity, disconnecting one must not select the other.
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
            errorText = suspended ? "Select an external display to continue." : nil
            return
        }
        // Some adapters briefly report 1 × 1 while changing the link timing.
        // Never promote the placeholder to the user's original desktop.
        guard live.width > 1, live.height > 1 else { settling = true; return }
        load(candidate, live: live, explicit: false)
    }

    func select(_ id: CGDirectDisplayID) {
        guard !switching else { return }
        scan()
        guard !settling, screens.contains(where: { $0.id == id }) else { return }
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
            // Honor external changes as the new baseline, including when quitting.
            original = live
            expected = live
            let knownDesktop = current == .desktop
            let accepted = current != nil && authorized[identity(screen.id)] == current
            suspended = !newDisplay || (!knownDesktop && !accepted)
            errorText = suspended ? "Enable rules or choose a profile." : nil
        }
        if explicit {
            needsChoice = false
            ambiguousID = screens.contains { $0.id != screen.id && identity($0.id) == preferred } ? screen.id : nil
            authorize()
        }
    }

    func apply(_ mode: Mode, userInitiated: Bool) {
        guard !switching, !settling, let id = selected?.id,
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
            errorText = "This mode is unavailable on the current connection."
            return
        }
        change(id, to: target)
    }

    func restore() {
        guard !switching, modified else { return }
        scan()
        guard !settling, modified, let id = selected?.id, let original else { return }
        change(id, to: original)
    }

    private func change(_ id: CGDirectDisplayID, to target: CGDisplayMode) {
        guard eligible(id), identity(id) == preferred, let live = CGDisplayCopyDisplayMode(id),
              live.ioDisplayModeID == expected?.ioDisplayModeID else { scan(); return }
        switching = true
        defer { switching = false }
        guard CGDisplaySetDisplayMode(id, target, nil) == .success else {
            suspended = true
            errorText = "macOS rejected this display mode."
            return
        }
        expected = target
        current = describe(target)
        errorText = nil
    }
}
