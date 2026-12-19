import AppKit
import Profiles
import Panel
import SwiftUI

extension Profile {
    var symbol: String {
        switch self {
        case .daily: return "sun.max"
        case .work: return "briefcase"
        case .eco: return "leaf"
        case .smooth: return "wind"
        case .gaming: return "gamecontroller"
        case .custom: return "slider.horizontal.3"
        }
    }
    var hint: String {
        switch self {
        case .daily: return "Keep the desktop at up to 60 Hz"
        case .work: return "Prefer a faster refresh rate at the current scale"
        case .eco: return "Use a smaller desktop at the same pixel density"
        case .smooth: return "Prefer 75 Hz at the same desktop size"
        case .gaming: return "Prefer 120 Hz for games"
        case .custom: return "Apply your saved display settings"
        }
    }

}

struct AppChoice: Identifiable, Hashable {
    let id: String
    let name: String
    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
    init(_ app: NSRunningApplication) {
        let name = app.localizedName ?? app.executableURL?.lastPathComponent ?? ""
        self.init(id: Automatic.key(bundleID: app.bundleIdentifier,
                                    executable: app.executableURL?.path, name: name), name: name)
    }
}

struct Reading {
    let time: TimeInterval
    let value: Int
}

@MainActor
final class Dashboard: NSObject, ObservableObject {
    private let display = DisplayEngine()
    private var catalog: ProfileCatalog?
    private let gpu = GPUSampler()
    private var internalMode: String?
    private(set) var customProfiles: [CustomProfile] = []
    private(set) var availableModes: [Mode] = []
    var screenKey: String? { display.screenKey }
    var savedHere: [CustomProfile] { customProfiles.filter { $0.screenKey == screenKey } }
    var options: [Profile] { Profile.allCases + savedHere.map { .custom($0.id) } }
    var screens: [ExternalScreen] { display.screens }
    var activeScreen: ExternalScreen? { display.selected }
    var screenTitle: String {
        if let screen = activeScreen { return screen.name }
        if !screens.isEmpty { return "Choose display" }
        return internalMode == nil ? "Pulso" : "Built-in display"
    }

    private func updateCatalog() {
        availableModes = Array(Set(display.modes)).sorted {
            ($0.width, $0.height, $0.scale, $0.hz) > ($1.width, $1.height, $1.scale, $1.hz)
        }
        catalog = display.baseline.map {
            return ProfileCatalog(modes: availableModes, baseline: $0, knownPanel: ProfileCatalog.hasDesktopPresets(availableModes),
                                  custom: customProfiles, screenKey: display.screenKey)
        }
        internalMode = nil
        if !display.connected {
            for screen in NSScreen.screens {
                guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                      CGDisplayIsBuiltin(id) != 0, let m = CGDisplayCopyDisplayMode(id) else { continue }
                let hz = m.refreshRate > 0 ? " · \(Int(m.refreshRate.rounded())) Hz" : ""
                internalMode = "\(m.width) × \(m.height)" + (m.pixelWidth > m.width ? " HiDPI" : "") + hz
                break
            }
        }
    }
    func selectScreen(_ id: CGDirectDisplayID) {
        display.select(id)
        updateCatalog()
        reevaluate()
    }
    private let defaults: UserDefaults
    private let workspace = NSWorkspace.shared
    private var protection = GuardState()
    private var timer: Timer?
    private var changedScreen: Timer?
    private var changedApp: Timer?
    private var sleeping = false
    private var visible = false
    private var lastFront: AppChoice?
    private var active = Set<String>()
    private var detectedGames = Set<String>()
    private var manual: Profile = .daily
    private(set) var connected = false
    private(set) var mode: Mode?
    private(set) var level = 0
    private(set) var source: Int32 = -1
    private(set) var low = false
    private(set) var limited = false
    private(set) var selected: Profile = .daily
    private(set) var explanation = ""
    private(set) var readings: [Reading] = []
    private(set) var usage: Int?
    private(set) var automatic: Bool
    private(set) var fallback: Profile
    private(set) var rules: [AppRule]
    @Published private(set) var showNumber: Bool
    private(set) var choices: [AppChoice] = []
    private(set) var paused = false
    var onStatus: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        customProfiles = (try? JSONDecoder().decode([CustomProfile].self, from: defaults.data(forKey: "customProfiles") ?? Data())) ?? []
        defaults.register(defaults: ["automatic":true, "number":true, "fallback":"work"])
        automatic = defaults.bool(forKey: "automatic")
        showNumber = defaults.bool(forKey: "number")
        fallback = Profile(rawValue: defaults.string(forKey:"fallback") ?? "") ?? .work
        rules = (try? JSONDecoder().decode([AppRule].self, from: defaults.data(forKey: "rules") ?? Data())) ?? []
        super.init()
    }

    var thermal: String {
        switch level {
        case 0: return "Normal"
        case 1: return "Fair"
        case 2: return "Serious"
        case 3: return "Critical"
        default: return "Unknown"
        }
    }
    var power: String {
        if low { return "Low Power Mode" }
        return source == 1 ? "Plugged in" : source == 0 ? "Battery" : "Unknown"
    }
    var modeLabel: String {
        if let mode { return mode.description }
        if connected { return "Unknown display mode" }
        if !screens.isEmpty { return "Control paused" }
        return internalMode ?? "No active external display"
    }
    var info: String {
        "Pulso · GPU \(usage.map { "\($0) %" } ?? "—") · Thermal state \(thermal.lowercased())\n\(modeLabel) · \(power)"
    }
    func target(_ p: Profile) -> Mode? { catalog?.target(p) }
    func label(_ p: Profile) -> String {
        if case let .custom(id) = p {
            return customProfiles.first { $0.id == id }?.name ?? "Unavailable profile"
        }
        return p.label
    }
    func description(for p: Profile) -> String {
        guard let mode = target(p) else { return "Unavailable on this connection" }
        return "\(mode.width) × \(mode.height) · " + (mode.scale == 2 ? "HiDPI" : "Standard")
    }
    func ruleLabel(_ p: Profile) -> String {
        guard let mode = target(p) else { return label(p) }
        return "\(label(p)) · \(mode.hz) Hz" + (mode.scale == 1 ? " · Standard" : "")
    }

    func start() {
        let wc = workspace.notificationCenter
        let nc = NotificationCenter.default
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didLaunchApplicationNotification] {
            wc.addObserver(self, selector: #selector(focus), name: event, object: nil)
        }
        for event in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification] {
            wc.addObserver(self, selector: #selector(sleepNow), name: event, object: nil)
        }
        for event in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wc.addObserver(self, selector: #selector(wake), name: event, object: nil)
        }
        for event in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            nc.addObserver(self, selector: #selector(powerChange), name: event, object: nil)
        }
        nc.addObserver(self, selector: #selector(screen), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        rescan()
        schedule()
    }

    func stop() {
        sleeping = true
        cancelTimers()
        workspace.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        display.restore()
    }

    func setVisible(_ flag: Bool) {
        visible = flag
        if flag { tick() }
        schedule()
    }

    private func cancelTimers() {
        timer?.invalidate()
        changedApp?.invalidate()
        changedScreen?.invalidate()
    }
    @objc private func sleepNow() {
        sleeping = true
        cancelTimers()
        readings.removeAll()
    }
    @objc private func wake() {
        sleeping = false
        screen()
        schedule()
    }

    @objc private func focus() {
        guard !sleeping, automatic, !rules.isEmpty else { return }
        changedApp?.invalidate()
        changedApp = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reevaluate() }
        }
    }
    @objc private func powerChange() {
        guard !sleeping else { return }
        evaluate()
    }
    @objc private func screen() {
        guard !sleeping else { return }
        changedScreen?.invalidate()
        changedScreen = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.rescan() }
        }
    }
    private func rescan() {
        display.scan()
        if display.settling { screen(); return }
        updateCatalog()
        updateApps()
        tick()
    }
    private func schedule() {
        timer?.invalidate()
        guard !sleeping else { return }
        let t = Timer(timeInterval: visible ? 1.5 : 5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = visible ? 0.2 : 0.8
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    @objc private func tick() {
        guard !sleeping else { return }
        let now = ProcessInfo.processInfo.systemUptime
        usage = gpu.read()
        readings.removeAll { now - $0.time > 60 }
        if let usage, now - (readings.last?.time ?? -.infinity) >= 0.8 {
            readings.append(Reading(time: now,value: usage))
        }
        if automatic && rules.contains(where: { $0.id.hasPrefix("exe:") }) {
            detectedGames = WineGames.running()
        }
        evaluate()
    }
    func loadChoices() {
        updateApps(list: true)
        objectWillChange.send()
    }
    private func updateApps(list: Bool = false) {
        guard list || (automatic && !rules.isEmpty) else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        if let app = workspace.frontmostApplication, app.processIdentifier != me {
            lastFront = AppChoice(app)
        }
        let apps = workspace.runningApplications.filter { $0.processIdentifier != me && !$0.isTerminated }
        active = Set(apps.map { AppChoice($0).id })
        if let key = lastFront?.id, !active.contains(key) { lastFront = nil }
        if list || rules.contains(where: { $0.id.hasPrefix("exe:") }) {
            detectedGames = WineGames.running()
        }
        if list {
            var items = [String: AppChoice]()
            for app in apps where app.activationPolicy == .regular {
                let choice = AppChoice(app)
                if !choice.name.isEmpty && !choice.id.isEmpty { items[choice.id] = choice }
            }
            for key in detectedGames { items[key] = AppChoice(id:key,name:String(key.dropFirst(4))) }
            choices = items.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func reevaluate(explicit: Bool = false) {
        if explicit { display.scan(); updateCatalog() }
        updateApps()
        evaluate(explicit: explicit)
    }
    private func evaluate(explicit: Bool = false) {
        let sys = ProcessInfo.processInfo
        source = PanelPower()
        low = sys.isLowPowerModeEnabled
        level = sys.thermalState.rawValue
        limited = protection.limited(ac: source == 1, low: low, thermal: level, now: sys.systemUptime)
        let running = active.union(detectedGames)
        let front = lastFront?.id
        let desire = automatic ? Automatic.resolve(front: front, running: running, rules: rules, fallback: fallback) : manual
        let choice = catalog?.choose(desire, limited: limited)
        let blocked = limited && target(desire) != choice
        let missing = target(desire) == nil
        selected = (blocked || missing) ? .daily : desire
        if let choice { display.apply(choice, userInitiated: explicit) }
        connected = display.connected
        mode = display.current
        paused = display.suspended || choice == nil
        if !connected { explanation = screens.isEmpty ? "Connect an external display to use profiles." : "Choose a display to control." }
        else if choice == nil { explanation = "No safe fallback at 60 Hz or less at this scale." }
        else if let error = display.errorText { explanation = error }
        else if limited {
            let cause = level >= 2 ? "Thermal protection" : low ? "Low Power Mode" : source == 0 ? "Battery" : source != 1 ? "Unknown power source" : "Waiting for 30 s of stable conditions"
            explanation = "\(cause) · 60 Hz limit"
        } else if missing { explanation = "\(label(desire)) unavailable · Using Daily" }
        else {
            let match = Automatic.match(front: front, running: running, rules: rules)
            let origin = automatic ? (match?.name ?? "Default") : "Manual"
            explanation = desire == .work && choice == target(.daily) ? "\(origin) · No faster mode at this scale" : "\(origin) · \(label(selected))"
        }
        onStatus?()
        if visible { objectWillChange.send() }
    }

    func choose(_ p: Profile) {
        guard target(p) != nil else { return }
        manual = p
        storeAutomatic(false, resume: true)
    }
    func setAuto(_ flag: Bool) {
        if !flag && automatic { manual = selected }
        storeAutomatic(flag, resume: flag)
    }
    private func storeAutomatic(_ flag: Bool, resume: Bool) {
        automatic = flag
        defaults.set(flag, forKey: "automatic")
        reevaluate(explicit: resume)
    }
    func setBase(_ p: Profile) {
        fallback = p
        defaults.set(p.rawValue, forKey: "fallback")
        reevaluate()
    }
    func setNumber(_ value: Bool) {
        showNumber = value
        defaults.set(value, forKey: "number")
        onStatus?()
    }
    // A saved profile is always local to the selected display. Recheck immediately
    // before saving in case the user moved the video cable while editing.
    func saveProfile(_ record: CustomProfile, apply: Bool) -> String? {
        display.scan()
        updateCatalog()
        guard !display.settling, screenKey == record.screenKey, availableModes.contains(record.mode),
              target(.daily) != nil else {
            reevaluate()
            return "This display mode is no longer available. Check the connection."
        }
        guard let name = CustomProfile.validName(record.name, existing: savedHere, excluding: record.id) else {
            return "Use a unique name of up to 32 characters."
        }
        let updated = CustomProfile(id: record.id, name: name, screenKey: record.screenKey, mode: record.mode)
        var records = customProfiles
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            guard records[index].screenKey == record.screenKey else { return "Display changed." }
            records[index] = updated
        } else {
            records.append(updated)
        }
        guard let data = try? JSONEncoder().encode(records) else { return "Unable to save this profile." }
        defaults.set(data, forKey: "customProfiles")
        customProfiles = records
        updateCatalog()
        if apply { choose(.custom(record.id)) } else { reevaluate() }
        return nil
    }

    func removeProfile(_ record: CustomProfile) {
        let profile = Profile.custom(record.id)
        guard customProfiles.contains(record) else { return }
        customProfiles.removeAll { $0.id == record.id }
        rules.removeAll { $0.profile == profile }
        if fallback == profile {
            fallback = .work
            defaults.set(fallback.rawValue, forKey: "fallback")
        }
        if manual == profile { manual = .daily }
        defaults.set(try? JSONEncoder().encode(customProfiles), forKey: "customProfiles")
        defaults.set(try? JSONEncoder().encode(rules), forKey: "rules")
        updateCatalog()
        reevaluate()
    }

    func setRule(_ app: AppChoice, _ profile: Profile?) {
        rules.removeAll { $0.id == app.id }
        if let profile { rules.append(AppRule(id: app.id, name: app.name, profile: profile)) }
        if let data = try? JSONEncoder().encode(rules) { defaults.set(data, forKey: "rules") }
        reevaluate()
    }
}
