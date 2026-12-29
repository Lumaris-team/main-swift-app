import SwiftUI

struct LoginView: View {
    @EnvironmentObject var auth: AuthManager

    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.cyan)
                Text("Lumaris")
                    .font(.largeTitle.bold())
                Text("Vos cours et révisions, au même endroit.")
                    .foregroundStyle(.secondary)

                VStack(spacing: 14) {
                    TextField("Identifiant", text: $username)
                        .textContentType(.username)
                        .padding(14)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    SecureField("Mot de passe", text: $password)
                        .textContentType(.password)
                        .padding(14)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.pink)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        // busy doit être posé avant le Task : sinon un second
                        // clic (ou Entrée) peut lancer une 2e requête login
                        // pendant que la 1re est encore en vol.
                        guard !busy,
                              !username.trimmingCharacters(in: .whitespaces).isEmpty,
                              !password.isEmpty else { return }
                        busy = true
                        Task { await performLogin() }
                    } label: {
                        Text(busy ? "Connexion…" : "Se connecter")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(.cyan)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                }
                .frame(maxWidth: 380)
                .padding(.horizontal, 32)
                HStack(spacing: 24) {
                    Link("Découvrir sans compte", destination: URL(string: Config.siteBase + "/#fonctionnalites")!)
                    LumaQuizJoinButton {
                        Text("Rejoindre un quiz")
                    }
                }
                Spacer()
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func performLogin() async {
        error = nil
        defer { busy = false }
        do {
            try await auth.login(
                username: username.trimmingCharacters(in: .whitespaces),
                password: password
            )
        } catch {
            self.error = error.localizedDescription
        }
    }
}
