import SwiftUI
import Profiles

struct Preferences: View {
    @ObservedObject var model: Dashboard
    var back: () -> Void

    var body: some View {
        VStack(alignment: .leading,spacing: 13) {
            HStack {
                Button(action: back) {
                    Image(systemName:"chevron.left").frame(width:22,height:22)
                }.buttonStyle(.plain).accessibilityLabel("Back").keyboardShortcut("[",modifiers:.command)
                Text("Rules & Settings").font(.system(size:15,weight:.semibold))
                Spacer()
                Toggle("Automatic", isOn: Binding(get: { model.automatic },set: model.setAuto))
                    .toggleStyle(.switch).controlSize(.small)
            }
            Divider()
            VStack(alignment:.leading, spacing:8) {
                HStack {
                    Text("Default profile")
                    Spacer()
                    Menu(model.label(model.fallback)) {
                        ForEach(model.options,id:\.self) { p in
                            Button(model.label(p)) { model.setBase(p) }
                        }
                    }.frame(width:150).accessibilityLabel("Default profile").accessibilityValue(model.label(model.fallback))
                }
                HStack {
                    Text("App rules").fontWeight(.medium)
                    Spacer()
                    Menu {
                        ForEach(model.choices.filter { app in !model.rules.contains { $0.id == app.id } }) { app in
                            Menu(app.name) { targets(app) }
                        }
                    } label: {
                        Label("Add",systemImage:"plus")
                    }
                    .fixedSize().menuStyle(.borderlessButton)
                    .accessibilityLabel("Add an app rule")
                    Button(action: model.loadChoices) {
                        Image(systemName:"arrow.clockwise")
                    }.buttonStyle(.plain).help("Refresh running apps").accessibilityLabel("Refresh apps")
                }.frame(height:23)
                if model.rules.isEmpty {
                    Text("Choose a running app and a profile. Gaming and Wine rules stay active until the app quits.")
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
                                    Menu(model.label(rule.profile)) { targets(app) }
                                        .frame(width:133)
                                        .accessibilityLabel("Profile for \(rule.name)")
                                        .accessibilityValue(model.label(rule.profile))
                                    Button { model.setRule(app,nil) } label: {
                                        Image(systemName:"minus.circle").foregroundStyle(.secondary)
                                    }.buttonStyle(.plain).accessibilityLabel("Remove rule for \(rule.name)")
                                }.frame(height:25)
                            }
                        }
                    }.frame(height:CGFloat(min(4,model.rules.count))*28)
                }
                Text(model.automatic ? "Rules apply immediately. The screen may briefly flicker when the mode changes." : "Turn on Automatic to use these rules.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            VStack(alignment: .leading,spacing: 5) {
                Label("60 Hz protection",systemImage:"shield.lefthalf.filled").fontWeight(.medium)
                Text("Applies on battery, in Low Power Mode or under serious thermal pressure. Higher rates resume after 30 stable seconds.")
                    .font(.system(size:12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            HStack {
                Text("Show GPU in the menu bar")
                Spacer()
                Toggle("GPU percentage",isOn:Binding(get:{model.showNumber},set:model.setNumber))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .padding(18)
        .onAppear { model.loadChoices() }
    }

    @ViewBuilder private func targets(_ app: AppChoice) -> some View {
        ForEach(model.options,id:\.self) { p in
            Button(model.ruleLabel(p)) {
                model.setRule(app,p)
            }
        }
    }
}
