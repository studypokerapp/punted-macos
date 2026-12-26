import PuntedCore
import SwiftUI

/// Choices kept between launches. Opened with ⌘, or from the sidebar.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates
    @AppStorage("showStats") private var showStats = false
    @AppStorage("inBB") private var inBB = true
    @AppStorage(Reports.key) private var sendCrashReports = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Hand list") {
                Toggle(isOn: $showStats) {
                    Text("Always show statistics")
                    Text("Keeps the numbers for the filtered hands above the list (⌘⇧S).")
                }
                Picker("Hands per page", selection: $model.pageSize) {
                    ForEach(AppModel.pageSizes, id: \.self) { Text("\($0)").tag($0) }
                }
            }
            Section("Games in the sidebar") {
                ForEach(Game.allCases, id: \.self) { game in
                    Toggle(isOn: Binding(get: { model.showsGame(game) }, set: { model.setShows(game, $0) })) {
                        Text(game.label)
                        if let count = model.counts[game] { Text(count == 1 ? "1 hand" : "\(count.formatted()) hands") }
                    }
                    .disabled(model.showsGame(game) && !model.canHide(game))
                }
            }
            Section("Updates") {
                LabeledContent("Version", value: Updates.version)
                if updates.available {
                    @Bindable var updates = updates
                    Toggle(isOn: $updates.automatic) {
                        Text("Check for updates automatically")
                        Text("Only the list of versions is fetched. Your hands stay on this Mac.")
                    }
                    Button("Check Now") { updates.check() }
                } else {
                    Text("This copy was built from source, so it doesn't update itself.").foregroundStyle(Theme.muted)
                }
            }
            if Reports.available {
                Section("Crash reports") {
                    Toggle(isOn: $sendCrashReports) {
                        Text("Send crash reports")
                        Text("Off unless you turn it on. A report says where Punted crashed and which Mac, macOS and version. Your hands stay on this Mac.")
                    }
                    .onChange(of: sendCrashReports) { _, on in Reports.apply(on) }
                }
            }
            Section("Replay") {
                Picker("Show amounts in", selection: $inBB) {
                    Text("Big blinds").tag(true)
                    Text("Money").tag(false)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
    }
}
