import SwiftUI
import Panel

@MainActor
struct MonitorUSB: View {
    let connected: Bool
    @StateObject private var panel = USBResponse()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Respuesta del panel")
                Spacer()
                switch panel.state {
                case .ready(let current):
                    Menu(current.title) {
                        ForEach([Level.normal, .fast, .faster], id: \.self) { level in
                            Button(level.title) { panel.choose(level) }
                                .disabled(level == current)
                        }
                    }
                    .frame(width: 102)
                    .accessibilityLabel("Respuesta del panel")
                    .accessibilityValue(current.title)
                case .failed:
                    Button("Reintentar") { panel.refresh(connected: connected) }
                case .busy:
                    ProgressView().controlSize(.small)
                case .offline:
                    Text("Sin conexión").foregroundStyle(.secondary)
                }
            }
            .frame(height: 24)
            Text(panel.state.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { panel.refresh(connected: connected) }
        .onChange(of: connected) { panel.refresh(connected: $0) }
        .onDisappear { panel.refresh(connected: false) }
    }
}

private enum Level: Int32 {
    case off, normal, fast, faster
    var title: String {
        switch self {
        case .off: return "Off"
        case .normal: return "Normal"
        case .fast: return "Fast"
        case .faster: return "Faster"
        }
    }
}

@MainActor
private final class USBResponse: ObservableObject {
    enum State {
        case offline, busy, ready(Level), failed(String)

        var caption: String {
            switch self {
            case .offline: return "Conectá el monitor por video y USB."
            case .busy: return "Consultando el monitor por USB…"
            case .ready: return "El ajuste por USB se conserva al cerrar la app."
            case .failed(let message): return message
            }
        }
    }

    private static let queue = DispatchQueue(label: "Pulso.usb", qos: .userInitiated)
    @Published private(set) var state: State = .offline
    private var requestID = UUID()

    func refresh(connected: Bool) {
        requestID = UUID()
        guard connected else { state = .offline; return }
        request()
    }

    func choose(_ target: Level) {
        guard case .ready(let current) = state, target != .off, target != current else { return }
        request(target: target, expected: current)
    }

    private func request(target: Level? = nil, expected: Level? = nil) {
        let id = requestID
        state = .busy
        Self.queue.async { [weak self] in
            var before: Int32 = -1
            // PanelResponse contrasta el valor previo y relee el panel después del cambio.
            let result = PanelResponse(target?.rawValue ?? -1, expected?.rawValue ?? -1, &before)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestID == id else { return }
                if let level = Level(rawValue: result), target == nil || level == target {
                    self.state = .ready(level)
                } else if result == -2 {
                    self.state = .failed("El valor cambió en el monitor. Volvé a consultarlo.")
                } else if target != nil {
                    self.state = .failed("No se confirmó el cambio. Volvé a leer el valor.")
                } else {
                    self.state = .failed("No se pudo leer el monitor. Revisá el cable USB.")
                }
            }
        }
    }
}
