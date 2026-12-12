import SwiftUI

struct LoginView: View {
    @EnvironmentObject var auth: AuthManager

    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    private let accent = AppTheme.uiAccent
    private let accentStrong = AppTheme.uiAccentStrong

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    Spacer(minLength: 32)

                    // Logo — tuile dégradée accent avec icône
                    ZStack {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(
                                LinearGradient(colors: [accent, accentStrong],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .frame(width: 96, height: 96)
                            .shadow(color: accent.opacity(0.45), radius: 24, y: 8)
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(spacing: 6) {
                        Text("Lumaris")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.uiText)
                        Text("Workspace, matières et révisions")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.uiMuted)
                    }

                    // Carte de connexion
                    VStack(spacing: 14) {
                        field(icon: "person.fill", placeholder: "Identifiant") {
                            TextField("", text: $username)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(AppTheme.uiText)
                        }
                        field(icon: "lock.fill", placeholder: "Mot de passe") {
                            SecureField("", text: $password)
                                .textContentType(.password)
                                .foregroundStyle(AppTheme.uiText)
                        }

                        if let error {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                Text(error)
                                    .font(.footnote)
                                    .multilineTextAlignment(.leading)
                            }
                            .foregroundStyle(AppTheme.uiDanger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }

                        Button {
                            Task { await performLogin() }
                        } label: {
                            ZStack {
                                if busy {
                                    ProgressView().tint(.white)
                                } else {
                                    Text("Se connecter")
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                LinearGradient(colors: [accent, accentStrong],
                                               startPoint: .leading, endPoint: .trailing)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: accent.opacity(busy ? 0.15 : 0.4), radius: 16, y: 6)
                        }
                        .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                        .opacity(busy || username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty ? 0.55 : 1)
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                    )
                    .padding(.horizontal, 28)

                    Spacer(minLength: 24)

                    Text("lumaris.fr.eu.org")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.uiMuted.opacity(0.7))
                }
                .padding(.vertical, 24)
            }
            .background { AppTheme.fallback.backgroundView() }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// Champ de saisie avec icône — style grouped des Réglages iOS.
    private func field<Content: View>(icon: String, placeholder: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 22)
            content()
                .font(.body)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.uiLine, lineWidth: 1)
        )
    }

    private func performLogin() async {
        busy = true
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
