import SwiftUI

/// Login minimal — même flow que l'app iOS (appKey, pas de Turnstile).
struct WatchLoginView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Identifiant", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe", text: $password)
                }
                .disabled(busy)
                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                Section {
                    Button {
                        // busy synchrone : empêche un second appui pendant la requête.
                        guard !busy, !username.isEmpty, !password.isEmpty else { return }
                        busy = true
                        Task { await submit() }
                    } label: {
                        if busy { ProgressView() } else { Text("Se connecter") }
                    }
                    .disabled(busy || username.isEmpty || password.isEmpty)
                }
                Section {
                    NavigationLink("Découvrir Lumaris") {
                        List {
                            Label("Tâches et événements", systemImage: "checklist")
                            Label("Matières", systemImage: "book")
                            Label("Planning", systemImage: "calendar")
                            Text("Retrouvez le guide complet et les quiz sur lumaris.fr.eu.org.")
                        }.navigationTitle("Lumaris")
                    }
                }
                Section("Lumaris Pro") {
                    Text("Luma à la voix, IA des chapitres, synthèse globale et ÉcoleDirecte.")
                        .font(.footnote)
                    Text("99 € / an · 14 jours offerts à la création · renouvellement manuel")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Link("Découvrir la formule", destination: URL(string: "https://lumaris.fr.eu.org/pro")!)
                }
            }
            .navigationTitle("Lumaris")
        }
    }

    private func submit() async {
        error = nil
        defer { busy = false }
        do {
            try await auth.login(username: username.trimmingCharacters(in: .whitespaces), password: password)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
