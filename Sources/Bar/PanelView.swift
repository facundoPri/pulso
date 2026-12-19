import SwiftUI
import Perfil

struct PanelView: View {
    @ObservedObject var model: Dashboard
    @State var settings = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settings {
                Preferences(model: model) { settings = false }
            } else {
                dashboard
            }
        }
        .frame(width: 364)
        .fixedSize(horizontal: true, vertical: true)
    }

    @ViewBuilder private var monitorTitle: some View {
        if model.screens.count > 1 || (!model.connected && !model.screens.isEmpty) {
            Menu {
                ForEach(Array(model.screens.enumerated()),id: \.element.id) { index, screen in
                    Button { model.selectScreen(screen.id) } label: {
                        let name = "\(index + 1). \(screen.name)"
                        if model.activeScreen?.id == screen.id {
                            Label(name,systemImage:"checkmark")
                        } else { Text(name) }
                    }
                }
            } label: {
                Text(model.screenTitle).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel("Elegir monitor")
            .help("Elegí el monitor al que se aplicarán los perfiles.")
        } else {
            Text(model.screenTitle).lineLimit(1).truncationMode(.middle).help(model.screenTitle)
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName:model.connected ? "display" : "laptopcomputer")
                    .font(.system(size: 23,weight: .medium))
                    .foregroundStyle(model.connected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading,spacing: 2) {
                    HStack {
                        monitorTitle
                            .font(.system(size:15,weight:.semibold))
                        Spacer()
                        Label(model.power,systemImage: model.source == 1 ? "bolt.fill" : "battery.50").fixedSize()
                            .font(.system(size: 11,weight:.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(model.modeLabel)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal,18).padding(.top,16).padding(.bottom,14)
            Metrics(model:model)
                .padding(.horizontal,14)
            if model.connected {
                profiles
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Label(model.screens.isEmpty ? "Perfiles de pantalla" : "Control en pausa", systemImage: "display.2")
                        .font(.system(size:13,weight:.semibold))
                    Text(model.screens.isEmpty
                         ? "Conectá un monitor en modo extendido para ver sus perfiles. Podés preparar las reglas ahora."
                         : "Elegí un monitor en el menú de arriba. Pulso solo cambia el que elijas.")
                        .font(.system(size:12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(18)
            }
            Divider()
            footer
        }
    }

    private var profiles: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment:.leading,spacing: 3) {
                    Text(model.paused ? "Control en pausa" : "Automático").font(.system(size:13,weight:.semibold))
                    Text(model.explanation)
                        .foregroundStyle(.secondary)
                        .font(.system(size:11))
                        .lineLimit(2)
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                if model.paused {
                    Button("Activar") { model.setAuto(true) }
                        .disabled(model.target(.diario) == nil)
                        .help("Permitir que Pulso aplique las reglas a esta pantalla.")
                } else {
                    Toggle("Automático",isOn: Binding(get:{ model.automatic },set:model.setAuto))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .help("Elegí un perfil abajo para pasar a modo manual.")
                }
            }
            .padding(.horizontal,18).padding(.vertical,14)
            Divider().padding(.horizontal,16)
            VStack(spacing: 1) {
                ForEach(Profile.allCases,id:\.self) { profile in
                    ProfileRow(model:model,profile:profile)
                }
            }
            .padding(.horizontal,9).padding(.vertical,7)
        }
    }

    private var footer: some View {
            HStack {
                Button { settings = true } label: {
                    Label("Reglas y ajustes",systemImage:"gearshape")
                }
                .keyboardShortcut(",",modifiers:.command)
                Spacer()
                Button("Salir") { NSApp.terminate(nil) }
                    .keyboardShortcut("q",modifiers: .command)
                    .help("Cerrar Pulso y restaurar el modo de pantalla inicial.")
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .padding(.horizontal,18).padding(.vertical,12)
    }
}

private struct ProfileRow: View {
    @ObservedObject var model: Dashboard
    let profile: Profile
    @State private var hover = false
    var body: some View {
        let selected = model.selected == profile && !model.paused
        let hz = model.target(profile)?.hz
        let locked = model.limited && (profile == .juego || profile == .fluido)
        let disabled = hz == nil || locked || !model.connected || model.target(.diario) == nil
        Button {
            model.choose(profile)
        } label: {
            HStack(spacing: 10) {
                Image(systemName:profile.symbol)
                    .font(.system(size:16,weight:.medium))
                    .frame(width:23)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing: 1) {
                    Text(profile.label).font(.system(size:13,weight:.medium))
                    Text(model.description(for: profile)).font(.system(size:11)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(hz.map { "\(model.limited && profile == .trabajo ? (model.target(.diario)?.hz ?? $0) : $0) Hz" } ?? "—")
                    .font(.system(size:12,weight:.medium)).monospacedDigit()
                Image(systemName: locked ? "lock" : "checkmark.circle.fill")
                    .font(.system(size:14,weight:.medium))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .opacity(selected || locked ? 1 : 0)
                    .frame(width:16)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal,10)
            .frame(height:43)
            .background(RoundedRectangle(cornerRadius:9,style:.continuous)
                .fill(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(hover && !disabled ? 0.065 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hover = $0 }
        .help(locked ? "El límite de 60 Hz está activo." : disabled ? "Modo no disponible en esta conexión." : "\(profile.hint). Activar \(profile.label) y pasar a control manual.")
    }
}

private struct Metrics: View {
    @ObservedObject var model: Dashboard
    @Environment(\.colorScheme) private var colorScheme
    private var thermalTint: Color { [.green,.yellow,.orange,.red][min(max(model.level,0),3)] }
    private var tint: Color { colorScheme == .dark ? .mint : Color(red: 0.02,green:0.5,blue:0.55) }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment:.leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Uso de GPU").font(.system(size:11,weight:.medium))
                    Spacer()
                    Text("1 min").font(.system(size:10))
                }.foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline,spacing:2) {
                    Text(model.usage.map(String.init) ?? "—")
                        .font(.system(size:26,weight:.semibold,design:.rounded)).monospacedDigit()
                    Text("%").font(.system(size:15,weight:.medium,design:.rounded)).foregroundStyle(.secondary)
                }.frame(height:27)
                Sparkline(points: model.readings, tint:tint)
                    .frame(height:21)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,14)
            .accessibilityElement(children:.combine)
            .help("Uso total de la GPU de la Mac en el último minuto.")
            Divider().frame(height:63)
            VStack(alignment:.leading,spacing: 7) {
                Text("Estado térmico").font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                HStack(spacing:5) {
                    Image(systemName:"thermometer.medium")
                        .foregroundStyle(thermalTint)
                    Text(model.thermal).font(.system(size:16,weight:.semibold))
                }.frame(height:24)
                HStack(spacing:4) {
                    ForEach(0..<4,id:\.self) { i in
                        Capsule().fill(i <= model.level ? thermalTint : Color.primary.opacity(0.11))
                            .frame(height:5)
                    }
                }.frame(height:14)
            }
            .frame(width:120,alignment:.leading)
            .padding(.horizontal,14)
            .accessibilityElement(children:.combine)
            .help("Presión térmica de la Mac según macOS. El adaptador no tiene una lectura disponible.")
        }
        .padding(.vertical,12)
        .background(RoundedRectangle(cornerRadius: 13,style:.continuous).fill(Color.primary.opacity(0.048)))
    }
}

private struct Sparkline: View {
    let points: [Reading]
    let tint: Color
    var body: some View {
        Canvas { context, size in
            guard let last = points.last else { return }
            let positions = points.map { reading in
                CGPoint(x:2 + CGFloat(1 - (last.time - reading.time)/60) * (size.width-4),
                        y:2 + (1-CGFloat(reading.value)/100) * (size.height-4))
            }
            var line = Path()
            line.addLines(positions)
            if let start = positions.first, let end = positions.last {
                var area = line
                area.addLine(to:CGPoint(x:end.x,y:size.height))
                area.addLine(to:CGPoint(x:start.x,y:size.height))
                area.closeSubpath()
                context.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.30),tint.opacity(0.02)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                context.stroke(line,with:.color(tint),style:StrokeStyle(lineWidth:1.6,lineCap:.round,lineJoin:.round))
                context.fill(Path(ellipseIn:CGRect(x:end.x-2,y:end.y-2,width:4,height:4)),with:.color(tint))
            }
        }
    }
}
