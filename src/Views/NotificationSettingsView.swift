import SwiftUI

/// Notifications de l’élève — réglages du compte, communs à ses appareils.
struct NotificationSettingsSection: View {
    @ObservedObject var store: WorkspaceStore
    @State private var preferences = NotificationPreferences()
    @State private var loaded = false
    @State private var message: String?

    var body: some View {
        Section {
            Toggle("Recevoir des notifications", isOn: binding(\.enabled))
            if preferences.enabled {
                Toggle("Nouvelles notes", isOn: binding(\.marks))
                Toggle("Cours annulés ou modifiés", isOn: binding(\.courses))
                Toggle("Devoirs modifiés ou supprimés", isOn: binding(\.homeworks))
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Ces choix sont enregistrés sur ton compte et s’appliquent à tous tes appareils. L’autorisation du système reste nécessaire sur chacun d’eux.")
        }
        .disabled(!loaded)
        .task { await load() }
    }

    private func binding(_ path: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { preferences[keyPath: path] },
            set: { value in
                preferences[keyPath: path] = value
                Task { await save() }
            }
        )
    }

    private func load() async {
        do {
            let entry = try await store.api.workspacePrefs()[NotificationPreferences.setting] as? [String: Any]
            preferences = NotificationPreferences(value: entry?["value"] as? [String: Any] ?? [:])
            loaded = true
        } catch {
            message = "Réglages indisponibles : \(error.localizedDescription)"
        }
    }

    private func save() async {
        do {
            try await store.api.workspacePrefPut(setting: NotificationPreferences.setting, value: preferences.value)
            message = nil
        } catch {
            message = "Réglage non enregistré : \(error.localizedDescription)"
        }
    }
}

/// Notifications des parents — réglages gardés uniquement sur cet appareil.
struct ParentNotificationSection: View {
    let api: APIClient
    @AppStorage(ParentNotificationPreferences.marksKey) private var marks = false
    @AppStorage(ParentNotificationPreferences.coursesKey) private var courses = false

    var body: some View {
        Section {
            Toggle("Nouvelles notes", isOn: $marks)
            Toggle("Cours annulés ou modifiés", isOn: $courses)
        } header: {
            Text("Notifications")
        } footer: {
            Text("Ces deux choix restent sur cet appareil.")
        }
        .onChange(of: marks) { _, _ in PushManager.shared.bind(api: api) }
        .onChange(of: courses) { _, _ in PushManager.shared.bind(api: api) }
    }
}
