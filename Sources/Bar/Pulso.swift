import AppKit
import SwiftUI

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
    private var warningShown: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle)
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.setAccessibilityLabel("Pulso")
        }
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        model.onStatus = { [weak self] in self?.refresh() }
        model.start()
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
        let summary = model.info + String(model.showNumber)
        guard last != summary else { return }
        let warning = model.level >= 2
        if warningShown != warning {
            warningShown = warning
            button.image = NSImage(systemSymbolName: warning ? "thermometer.high" : "display", accessibilityDescription: warning ? "Presión térmica elevada" : "Pulso")
        }
        button.imagePosition = model.showNumber ? .imageLeading : .imageOnly
        let title = model.showNumber ? " " + (model.usage.map { "\($0)%" } ?? "—") : ""
        if button.title != title { button.title = title }
        button.toolTip = model.info
        button.setAccessibilityValue(model.info)
        last = summary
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
    private func capture(_ folder: String) async {
        print("Bar:", item?.button?.title ?? "—", "Visible:", item?.isVisible ?? false)
        let current = model.mode
        model.loadChoices()
        for settings in [false,true] {
            for dark in [false,true] {
                let source = PanelView(model: model, settings: settings)
                    .background(Color(nsColor:.windowBackgroundColor))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let view = NSHostingView(rootView: source)
                let window = NSWindow(contentRect: NSRect(origin:.zero,size:view.fittingSize), styleMask:[.borderless], backing:.buffered,defer:false)
                window.appearance = .init(named: dark ? .darkAqua : .aqua)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                if settings {
                    // Dar tiempo a la lectura USB. Nunca se escribe en la captura.
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                    window.setContentSize(view.fittingSize)
                }
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { continue }
                view.cacheDisplay(in:view.bounds,to:rep)
                let url = URL(fileURLWithPath:folder).appendingPathComponent("\(settings ? "settings" : "main")-\(dark ? "dark" : "light").png")
                try? rep.representation(using:.png,properties:[:])?.write(to:url)
            }
        }
        print(model.info, model.explanation, model.readings.count, model.selected)
        print("Modo sin cambios:", current == model.mode)
    }
    #endif
}
