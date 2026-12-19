import SwiftUI
import Profiles

struct EditRequest: Identifiable {
    let id = UUID()
    let key: String
    let initial: Mode
    var existing: CustomProfile?
}

struct ProfileEditor: View {
    @ObservedObject var model: Dashboard
    let request: EditRequest
    let back: () -> Void
    @State private var name: String
    @State private var mode: Mode
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var editing: Bool

    init(model: Dashboard, request: EditRequest, back: @escaping () -> Void) {
        self.model = model
        self.request = request
        self.back = back
        _mode = State(initialValue: request.initial)
        _name = State(initialValue: request.existing?.name ?? "")
    }

    private var rates: [Int] { Set(model.availableModes.map(\.hz)).sorted(by: >) }
    private var sizes: [Mode] { model.availableModes.filter { $0.hz == mode.hz } }
    private var valid: String? {
        CustomProfile.validName(name, existing: model.savedHere, excluding: request.existing?.id)
    }
    private var available: Bool { model.screenKey == request.key && sizes.contains(mode) && model.target(.daily) != nil }
    private var restricted: Bool { model.limited && mode.hz > 60 }
    private func resolution(_ m: Mode) -> String {
        "\(m.width) × \(m.height) · \(m.scale == 2 ? "HiDPI" : "Standard")"
    }
    private func switchRate(_ rate: Int) {
        let choices = model.availableModes.filter { $0.hz == rate }
        if let selected = choices.first(where: {
            $0.width == mode.width && $0.height == mode.height && $0.scale == mode.scale
        }) ?? choices.first {
            mode = selected
            error = nil
        }
    }
    private func save(apply: Bool) {
        guard let valid, available, !apply || !restricted else { return }
        let profile = CustomProfile(id: request.existing?.id ?? request.id, name: valid,
                                    screenKey: request.key, mode: mode)
        error = model.saveProfile(profile, apply: apply)
        if error == nil { back() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Button(action: back) {
                    Image(systemName: "chevron.left").frame(width: 20, height: 24)
                }.buttonStyle(.plain).accessibilityLabel("Cancel").keyboardShortcut(.cancelAction)
                Text(request.existing == nil ? "New Profile" : "Edit Profile")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Profile name").fontWeight(.medium)
                TextField("e.g. Evening games", text: $name)
                    .textFieldStyle(.roundedBorder).focused($editing)
                    .accessibilityLabel("Profile name")
                if !name.isEmpty && valid == nil {
                    Text("Use a unique name of 1–32 characters.").font(.caption).foregroundStyle(.orange)
                }
            }
            Divider()
            Label(model.screenTitle,systemImage: "display")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            HStack {
                Text("Refresh rate")
                Spacer()
                Menu("\(mode.hz) Hz") {
                    ForEach(rates, id: \.self) { rate in
                        Button { switchRate(rate) } label: {
                            if rate == mode.hz { Label("\(rate) Hz", systemImage: "checkmark") }
                            else { Text("\(rate) Hz") }
                        }
                    }
                }.frame(width: 119).accessibilityLabel("Refresh rate").accessibilityValue("\(mode.hz) Hz")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Desktop resolution")
                Menu(resolution(mode)) {
                    ForEach(sizes, id: \.self) { size in
                        Button { mode = size; error = nil } label: {
                            if size == mode { Label(resolution(size),systemImage:"checkmark") }
                            else { Text(resolution(size)) }
                        }
                    }
                }
                .accessibilityLabel("Desktop resolution").accessibilityValue(resolution(mode))
                if let max = sizes.first {
                    Button {
                        mode = max
                    } label: {
                        Label(String("Highest at \(mode.hz) Hz · \(max.width) × \(max.height)"),
                              systemImage: mode == max ? "checkmark.circle.fill" : "arrow.up.right")
                            .font(.system(size: 11, weight: .medium))
                    }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                }
            }
            Group {
                if let error {
                    Text(error).foregroundStyle(.orange)
                } else if !available {
                    Text("Mode unavailable. Reconnect this display or choose another mode.").foregroundStyle(.orange)
                } else if restricted {
                    Text("60 Hz protection is active. Save this profile to use it later.").foregroundStyle(.secondary)
                } else {
                    Text("Only modes offered by this display and connection are listed. HiDPI uses more pixels to draw the same desktop.").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12)).fixedSize(horizontal: false,vertical: true)
            Divider()
            if confirmDelete, let saved = request.existing {
                Text("Delete this profile and its app rules?").font(.system(size:12,weight:.medium))
                HStack {
                    Button("Cancel") { confirmDelete = false }
                    Spacer()
                    Button("Delete Profile",role:.destructive) { model.removeProfile(saved); back() }
                }
            } else {
                HStack(spacing: 8) {
                    if request.existing != nil {
                        Button { confirmDelete = true } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).help("Delete profile").accessibilityLabel("Delete profile")
                    }
                    Spacer()
                    Button("Save") { save(apply: false) }
                        .disabled(valid == nil || !available)
                        .help("Updates to a profile in use take effect immediately.")
                    Button("Save & Apply") { save(apply: true) }
                        .buttonStyle(.borderedProminent)
                        .disabled(valid == nil || !available || restricted)
                        .help("Apply this profile and switch to manual control.")
                }
            }
        }
        .padding(18)
        .onAppear {
            // Text fields in an accessory app need a key panel for keyboard input.
            if ProcessInfo.processInfo.environment["PULSO_QA"] == nil {
                if #available(macOS 14.0, *) { NSApp.activate() }
                else { NSApp.activate(ignoringOtherApps: true) }
                editing = true
            }
        }
    }
}
