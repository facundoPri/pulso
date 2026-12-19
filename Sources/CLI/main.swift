import CoreGraphics
import Darwin
import Foundation
import Panel
import Profiles

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

func identify() throws -> CGDirectDisplayID {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
          Int(count) < ids.count else {
        throw Problem("Could not enumerate all displays.")
    }
    let external = ids.prefix(Int(count)).filter {
        CGDisplayIsBuiltin($0) == 0 && CGDisplayIsActive($0) != 0
    }
    guard external.count == 1, let id = external.first,
          CGDisplayIsAsleep(id) == 0, CGDisplayIsInMirrorSet(id) == 0 else {
        throw Problem("Connect one active external display in extended desktop mode.")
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
        let options = modes.compactMap(descriptor)
        return ProfileCatalog(modes: options, baseline: baseline, knownPanel: ProfileCatalog.hasDesktopPresets(options))
    }

    func current() throws -> CGDisplayMode {
        guard try identify() == id, let mode = CGDisplayCopyDisplayMode(id) else {
            throw Problem("The external display changed or disconnected.")
        }
        return mode
    }

    func set(_ mode: CGDisplayMode, replacing expected: Int32) throws {
        guard try current().ioDisplayModeID == expected else {
            throw Problem("Another process changed the display mode. Stopping.")
        }
        guard CGDisplaySetDisplayMode(id, mode, nil) == .success else {
            throw Problem("macOS rejected the requested mode.")
        }
        Thread.sleep(forTimeInterval: 2)
        guard try current().ioDisplayModeID == mode.ioDisplayModeID else {
            throw Problem("Could not confirm the display mode change.")
        }
    }
}

struct Environment {
    let source = PanelPower()
    let low = ProcessInfo.processInfo.isLowPowerModeEnabled
    let thermal = ProcessInfo.processInfo.thermalState.rawValue
    var ac: Bool { source == 1 }
    var status: String {
        let power = source == 1 ? "AC" : (source == 0 ? "Battery" : "Unknown")
        let state = [0: "Normal", 1: "Fair", 2: "Serious", 3: "Critical"][thermal] ?? "Unknown"
        return "Power: \(power) · Thermal state: \(state) · Low Power Mode: \(low ? "On" : "Off")"
    }
}

func report() throws {
    let env = Environment()
    print(env.status)
    let monitor = try Monitor()
    let current = try monitor.current()
    guard let baseline = descriptor(current) else {
        print("External display · \(current.width) × \(current.height) · Unsupported scale or refresh rate")
        return
    }
    print("External display · \(baseline)")
    let catalog = monitor.catalog(baseline: baseline)
    let limited = !env.ac || env.low || env.thermal >= 2
    for profile in Profile.allCases {
        let target = catalog.target(profile)
        let chosen = catalog.choose(profile, limited: limited)
        var note = ""
        if chosen != nil && target == nil {
            note = " (unavailable, using Daily)"
        } else if limited && chosen != target {
            note = " (limited by power or thermal state)"
        }
        print("  \(profile.label) → \(chosen?.description ?? "No compatible mode")\(note)")
    }
}

func follow(_ profile: Profile, monitor: Monitor) throws {
    let start = try monitor.current()
    guard let baseline = descriptor(start) else {
        throw Problem("Could not determine the scale or refresh rate of the original mode.")
    }
    let catalog = monitor.catalog(baseline: baseline)
    guard catalog.target(profile) != nil else {
        throw Problem("\(profile.label) is unavailable on this connection.")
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
                print("Original display mode restored.")
            } catch { print(error) }
        }
    }
    print("Following \(profile.label). Press Ctrl+C to restore the original mode and quit.")
    var state = GuardState()
    var last: Mode?
    while !stop {
        let current = try monitor.current()
        guard current.ioDisplayModeID == owned else {
            throw Problem("Another process changed the display mode. Stopping.")
        }
        let env = Environment()
        let limited = state.limited(ac: env.ac, low: env.low, thermal: env.thermal,
                                    now: ProcessInfo.processInfo.systemUptime)
        guard let requested = catalog.choose(profile, limited: limited) else {
            throw Problem("This profile has no compatible mode on the current connection.")
        }
        if descriptor(current) != requested {
            let selected = requested == baseline ? start : monitor.modes.first { descriptor($0) == requested }
            guard let selected else { throw Problem("Display mode unavailable.") }
            try monitor.set(selected, replacing: owned)
            owned = selected.ioDisplayModeID
        }
        if requested != last {
            print("\(env.status)\nConfirmed mode: \(requested)")
            last = requested
            fflush(stdout)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 4))
    }
}

let usage = """
Usage:
  pulso-cli status
  pulso-cli follow daily|work|eco|smooth|gaming
"""
let args = Array(CommandLine.arguments.dropFirst())
do {
    let command = args.first?.lowercased() ?? "status"
    if args.count <= 1, ["help", "-h", "--help"].contains(command) {
        print(usage)
    } else if args.count <= 1, ["status", "estado"].contains(command) {
        try report()
    } else if args.count == 2, ["follow", "seguir"].contains(command) {
        let name = args[1].lowercased()
        guard let profile = Profile(rawValue: name), Profile.allCases.contains(profile) else {
            throw Problem(usage)
        }
        try follow(profile, monitor: Monitor())
    } else {
        throw Problem(usage)
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
