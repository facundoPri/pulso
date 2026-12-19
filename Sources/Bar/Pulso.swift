import AppKit
import SwiftUI
import Profiles

@main
@MainActor
enum Pulso {
    static func main() {
        let app = NSApplication.shared
        let controller = MenuController()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
private final class MenuController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = Dashboard()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var last = ""
    private var meter: StatusMeter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: StatusMeter.length(showNumber: model.showNumber))
        self.item = item
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.setAccessibilityLabel("Pulso")
        }
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        model.onStatus = { [weak self] in self?.refresh() }
        model.start()
        // The optional launch profile only applies when exactly one external display is eligible.
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--profile"), args.indices.contains(index + 1),
           let requested = Profile(rawValue: args[index + 1]), Profile.allCases.contains(requested),
           model.screens.count == 1, model.target(requested) != nil {
            model.choose(requested)
        }
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["PULSO_QA"] {
            model.setVisible(true)
            Task { @MainActor [self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await capture(folder)
                NSApp.terminate(nil)
            }
            return
        }
        #endif
        if CommandLine.arguments.contains("--preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.show() }
        }
    }

    private func refresh() {
        guard let button = item?.button else { return }
        setMeter(StatusMeter(usage: model.usage, showNumber: model.showNumber, warning: model.level >= 2))
        let summary = model.info
        guard last != summary else { return }
        button.toolTip = summary
        button.setAccessibilityValue(summary)
        last = summary
    }

    private func setMeter(_ next: StatusMeter) {
        guard let item, meter != next else { return }
        if meter?.showNumber != next.showNumber {
            item.length = StatusMeter.length(showNumber: next.showNumber)
        }
        item.button?.image = next.image()
        meter = next
    }

    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil) }
        else { show() }
    }
    private func show() {
        guard let button = item?.button, !popover.isShown else { return }
        model.setVisible(true)
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
    func popoverDidClose(_ notification: Notification) {
        model.setVisible(false)
        popover.contentViewController = nil
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }

    #if DEBUG
    private func checkMeter(in folder: String) {
        guard let item, let button = item.button, let saved = meter else { return }
        defer { setMeter(saved) }

        var widths = Set<CGFloat>()
        var rows = [String]()
        for value: Int? in [0, 8, 30, 100, nil, 30] {
            let warning = rows.count == 5
            setMeter(StatusMeter(usage: value, showNumber: true, warning: warning))
            button.window?.layoutIfNeeded()
            button.layoutSubtreeIfNeeded()
            let width = button.bounds.width
            widths.insert(width)
            let label = value.map { "\($0)%" } ?? "—"
            rows.append("\(label) warning=\(warning) item=\(item.length) button=\(width) image=\(button.image?.size.width ?? 0)")
        }
        let passed = widths.count == 1 && (widths.first ?? 0) > 0
        rows.append(passed ? "PASS" : "FAIL")
        let url = URL(fileURLWithPath: folder).appendingPathComponent("status-layout.txt")
        try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func capture(_ folder: String) async {
        checkMeter(in: folder)
        print("Status item visible:", item?.isVisible ?? false)
        let current = model.mode
        model.loadChoices()
        var pages: [(String, Bool, EditRequest?)] = [("main", false, nil), ("settings", true, nil)]
        if let key = model.screenKey, let mode = model.target(.gaming) ?? model.mode {
            let record = CustomProfile(name: "Evening games", screenKey: key, mode: mode)
            pages.append(("profile", false, EditRequest(key: key, initial: mode, existing: record)))
        }
        for (page, settings, request) in pages {
            for dark in [false,true] {
                let source = PanelView(model: model, settings: settings, editor: request)
                    .background(Color(nsColor:.windowBackgroundColor))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let view = NSHostingView(rootView: source)
                let window = NSWindow(contentRect: NSRect(origin:.zero,size:view.fittingSize), styleMask:[.borderless], backing:.buffered,defer:false)
                window.appearance = .init(named: dark ? .darkAqua : .aqua)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                if settings {
                    // Allow the settings view to finish laying out its controls.
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                    window.setContentSize(view.fittingSize)
                }
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { continue }
                view.cacheDisplay(in:view.bounds,to:rep)
                let url = URL(fileURLWithPath:folder).appendingPathComponent("\(page)-\(dark ? "dark" : "light").png")
                try? rep.representation(using:.png,properties:[:])?.write(to:url)
            }
        }
        print(model.info, model.explanation, model.readings.count, model.selected)
        print("Display mode unchanged:", current == model.mode)
    }
    #endif
}
