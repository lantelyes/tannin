import SwiftUI

struct SettingsView: View {
    var body: some View {
        GeneralForm()
            .frame(width: 470)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The standard Settings window and Manage → General share preferences and updater state.
struct GeneralForm: View {
    @Environment(Updates.self) private var updates
    @AppStorage("showMenuBarItem") private var showMenuBarItem = false

    var body: some View {
        @Bindable var updates = updates
        Form {
            Section {
                Toggle(isOn: $showMenuBarItem) {
                    Text("Show Tannin in the Menu Bar")
                    Text("Launch games and check Steam Play.")
                }
            }
            Section {
                if updates.canUpdate {
                    Toggle(isOn: $updates.checksAutomatically) {
                        Text("Check for Updates Automatically")
                        Text("Tannin checks daily and asks before installing.")
                    }
                    UpdateStatusRow()
                } else {
                    LabeledContent("Version", value: updates.currentVersion)
                }
            } header: {
                Text("Tannin Updates")
            } footer: {
                Text("App updates include the latest game profiles.")
            }
        }
        .formStyle(.grouped)
    }
}
