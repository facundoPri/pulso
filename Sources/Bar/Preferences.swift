import SwiftUI
import Perfil

struct Preferences: View {
    @ObservedObject var model: Dashboard
    var back: () -> Void

    var body: some View {
        VStack(alignment: .leading,spacing: 13) {
            HStack {
                Button(action: back) {
                    Image(systemName:"chevron.left").frame(width:22,height:22)
                }.buttonStyle(.plain).accessibilityLabel("Volver").keyboardShortcut("[",modifiers:.command)
                Text("Reglas y ajustes").font(.system(size:15,weight:.semibold))
                Spacer()
                Toggle("Automático", isOn: Binding(get: { model.automatic },set: model.setAuto))
                    .toggleStyle(.switch).controlSize(.small)
            }
            Divider()
            VStack(alignment:.leading, spacing:8) {
                HStack {
                    Text("Perfil base")
                    Spacer()
                    Menu(model.fallback.label) {
                        ForEach([Profile.diario, .trabajo, .ahorro],id:\.self) { p in
                            Button(p.label) { model.setBase(p) }
                        }
                    }.frame(width:110).accessibilityLabel("Perfil base").accessibilityValue(model.fallback.label)
                }
                HStack {
                    Text("Reglas por app").fontWeight(.medium)
                    Spacer()
                    Menu {
                        ForEach(model.choices.filter { app in !model.rules.contains { $0.id == app.id } }) { app in
                            Menu(app.name) { targets(app) }
                        }
                    } label: {
                        Label("Añadir",systemImage:"plus")
                    }
                    .fixedSize().menuStyle(.borderlessButton)
                    .accessibilityLabel("Añadir regla para una app")
                    Button(action: model.loadChoices) {
                        Image(systemName:"arrow.clockwise")
                    }.buttonStyle(.plain).help("Actualizar la lista de apps abiertas").accessibilityLabel("Actualizar apps")
                }.frame(height:23)
                if model.rules.isEmpty {
                    Text("Elegí una app abierta y su perfil. Para los juegos de Wine y el perfil Juego, la regla dura hasta que cierres la app.")
                        .font(.system(size:12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                } else {
                    ScrollView {
                        VStack(spacing:3) {
                            ForEach(model.rules) { rule in
                                let app = AppChoice(id:rule.id,name:rule.name)
                                HStack {
                                    Text(rule.name).lineLimit(1)
                                    Spacer()
                                    Menu(rule.profile.label) { targets(app) }
                                        .frame(width:107)
                                        .accessibilityLabel("Perfil de \(rule.name)")
                                        .accessibilityValue(rule.profile.label)
                                    Button { model.setRule(app,nil) } label: {
                                        Image(systemName:"minus.circle").foregroundStyle(.secondary)
                                    }.buttonStyle(.plain).accessibilityLabel("Eliminar regla para \(rule.name)")
                                }.frame(height:25)
                            }
                        }
                    }.frame(height:CGFloat(min(4,model.rules.count))*28)
                }
                Text(model.automatic ? "Los modos dependen del monitor. Un cambio puede afectar la nitidez y provocar un parpadeo." : "Activá Automático para usar estas reglas.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            VStack(alignment: .leading,spacing: 5) {
                Label("Protección a 60 Hz",systemImage:"shield.lefthalf.filled").fontWeight(.medium)
                Text("Se activa con batería, bajo consumo o presión térmica seria o crítica. Para subir de nuevo espera 30 segundos estables.")
                    .font(.system(size:12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            if let screen = model.activeScreen, screen.supportsUSB, model.screens.count == 1 {
                MonitorUSB(connected:model.connected).id(screen.id)
                Divider()
            }
            HStack {
                Text("GPU en la barra de menú")
                Spacer()
                Toggle("Porcentaje de GPU",isOn:Binding(get:{model.showNumber},set:model.setNumber))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .padding(18)
        .onAppear { model.loadChoices() }
    }

    @ViewBuilder private func targets(_ app: AppChoice) -> some View {
        ForEach(Profile.allCases,id:\.self) { p in
            Button(model.ruleLabel(p)) {
                model.setRule(app,p)
            }
        }
    }
}
