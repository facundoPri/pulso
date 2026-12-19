import AppKit
import Perfil
import Panel
import SwiftUI

extension Profile {
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .diario: return "sun.max"
        case .trabajo: return "briefcase"
        case .ahorro: return "leaf"
        case .fluido: return "wind"
        case .juego: return "gamecontroller"
        }
    }
    var hint: String {
        switch self {
        case .diario: return "Escritorio de hasta 60 Hz"
        case .trabajo: return "Más Hz a la misma escala"
        case .ahorro: return "Menor resolución"
        case .fluido: return "Mayor fluidez"
        case .juego: return "Frecuencia alta para jugar"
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
    var screens: [ExternalScreen] { display.screens }
    var activeScreen: ExternalScreen? { display.selected }
    var screenTitle: String {
        if let screen = activeScreen { return screen.name }
        if !screens.isEmpty { return "Elegí una pantalla" }
        return internalMode == nil ? "Pulso" : "Pantalla integrada"
    }

    private func updateCatalog() {
        catalog = display.baseline.map {
            ProfileCatalog(modes: display.modes, baseline: $0, knownPanel: display.selected?.supportsUSB == true)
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
    private let defaults = UserDefaults.standard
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
    private var manual: Profile = .diario
    private(set) var connected = false
    private(set) var mode: Mode?
    private(set) var level = 0
    private(set) var source: Int32 = -1
    private(set) var low = false
    private(set) var limited = false
    private(set) var selected: Profile = .diario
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

    override init() {
        defaults.register(defaults: ["automatic":true, "number":true, "fallback":"trabajo"])
        automatic = defaults.bool(forKey: "automatic")
        showNumber = defaults.bool(forKey: "number")
        fallback = Profile(rawValue: defaults.string(forKey:"fallback") ?? "") ?? .trabajo
        rules = (try? JSONDecoder().decode([AppRule].self, from: defaults.data(forKey: "rules") ?? Data())) ?? []
        super.init()
    }

    var thermal: String {
        switch level {
        case 0: return "Normal"
        case 1: return "Moderado"
        case 2: return "Serio"
        case 3: return "Crítico"
        default: return "Sin datos"
        }
    }
    var power: String {
        if low { return "Bajo consumo" }
        return source == 1 ? "Enchufada" : source == 0 ? "Batería" : "Sin datos"
    }
    var modeLabel: String {
        if let mode { return mode.description }
        if connected { return "Modo de pantalla desconocido" }
        if !screens.isEmpty { return "Control en pausa" }
        return internalMode ?? "Sin monitor externo activo"
    }
    var info: String {
        "Pulso · GPU \(usage.map { "\($0) %" } ?? "—") · Estado térmico \(thermal.lowercased())\n\(modeLabel) · \(power)"
    }
    func target(_ p: Profile) -> Mode? { catalog?.target(p) }
    func description(for p: Profile) -> String {
        guard let mode = target(p) else { return "Sin modo compatible" }
        return "\(mode.width) × \(mode.height) · " + (mode.scale == 2 ? "HiDPI" : "Sin HiDPI")
    }
    func ruleLabel(_ p: Profile) -> String {
        guard let mode = target(p) else { return p.label }
        return "\(p.label) · \(mode.hz) Hz" + (mode.scale == 1 ? " sin HiDPI" : "")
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
        let blocked = limited && desire != .ahorro
        let missing = target(desire) == nil
        selected = (blocked || missing) ? .diario : desire
        if let choice { display.apply(choice, userInitiated: explicit) }
        connected = display.connected
        mode = display.current
        paused = display.suspended || choice == nil
        if !connected { explanation = screens.isEmpty ? "Se activa al conectar un monitor compatible." : "Elegí el monitor que querés controlar." }
        else if choice == nil { explanation = "No hay un modo seguro de hasta 60 Hz a esta escala." }
        else if let error = display.errorText { explanation = error }
        else if limited {
            let cause = level >= 2 ? "Calor" : low ? "Bajo consumo" : source == 0 ? "Batería" : source != 1 ? "Fuente desconocida" : "Esperando 30 s de estabilidad"
            explanation = "\(cause) · Límite de 60 Hz"
        } else if missing { explanation = "\(desire.label) no disponible · Se usa Diario" }
        else {
            let match = Automatic.match(front: front, running: running, rules: rules)
            let origin = automatic ? (match?.name ?? "Perfil base") : "Manual"
            explanation = desire == .trabajo && choice == target(.diario) ? "\(origin) · Sin frecuencia superior a esta escala" : "\(origin) · \(selected.label)"
        }
        onStatus?()
        if visible { objectWillChange.send() }
    }

    func choose(_ p: Profile) {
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
    func setRule(_ app: AppChoice, _ profile: Profile?) {
        rules.removeAll { $0.id == app.id }
        if let profile { rules.append(AppRule(id: app.id, name: app.name, profile: profile)) }
        if let data = try? JSONEncoder().encode(rules) { defaults.set(data, forKey: "rules") }
        reevaluate()
    }
}
