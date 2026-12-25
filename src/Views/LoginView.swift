import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var auth: AuthManager
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var discover = false
    @FocusState private var focus: Field?
    private enum Field { case username, password }
    private var identifier: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSubmit: Bool { !busy && !identifier.isEmpty && !password.isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image("LumarisLogo").resizable().scaledToFit().frame(width: 76, height: 76)
                        .shadow(color: .indigo.opacity(0.65), radius: 24).accessibilityHidden(true)
                    Text("Lumaris").font(.largeTitle.bold())
                    Text("Vos cours et révisions, au même endroit.")
                        .font(.headline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 18) {
                    field("Identifiant", icon: "person", active: focus == .username) {
                        TextField("Votre identifiant", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    field("Mot de passe", icon: "lock", active: focus == .password) {
                        SecureField("Votre mot de passe", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { submit() }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(Color(red: 1, green: 0.72, blue: 0.74))
                    }
                    Button(action: submit) {
                        HStack(spacing: 10) {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Connexion…" : "Se connecter").font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color(red: 0.36, green: 0.27, blue: 0.83), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .opacity(canSubmit || busy ? 1 : 0.65)
                }
                .disabled(busy)
                .padding(22)
                .background(Color(red: 0.064, green: 0.08, blue: 0.17).opacity(0.92), in: .rect(cornerRadius: 28))
                .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.16)) }

                HStack(spacing: 10) {
                    Button {
                        focus = nil
                        discover = true
                    } label: {
                        Label("Découvrir", systemImage: "sparkles")
                    }
                    .buttonStyle(.plain)
                    .modifier(LoginGhostChip())
                    Link(destination: URL(string: Config.siteBase + "/lumaquiz")!) {
                        Label("LumaQuiz", systemImage: "gamecontroller")
                    }
                    .modifier(LoginGhostChip())
                }
            }
            .frame(maxWidth: 450)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20).padding(.vertical, 44)
        }
        .background { TwilightBackground() }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $discover) { DiscoveryView() }
    }

    private func field<Content: View>(_ title: String, icon: String, active: Bool,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(AppTheme.uiAccent).accessibilityHidden(true)
                content().accessibilityLabel(title)
            }
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(active ? AppTheme.uiAccent : AppTheme.uiLine)
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        focus = nil
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await auth.login(username: identifier, password: password) }
            catch {
                self.error = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}

/// Petit bouton secondaire de l'écran de connexion — capsule translucide
/// discrète, ni lien texte nu ni bouton plein.
private struct LoginGhostChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, 12)
            .foregroundStyle(.white.opacity(0.92))
            .background(.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
    }
}

private struct TwilightBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.025, green: 0.04, blue: 0.11),
                                    Color(red: 0.12, green: 0.16, blue: 0.37), .indigo, .purple],
                           startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                for index in 1...105 {
                    let x = CGFloat(index * 47 % 107) / 107 * size.width
                    let y = CGFloat(index * index * 19 % 193) / 193 * size.height
                    let r: CGFloat = index.isMultiple(of: 7) ? 2 : 1
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.52)))
                }
                for layer in 0..<3 {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for i in 0...48 {
                        let t = CGFloat(i) / 48
                        let slope = abs(t - 0.5) * 0.4
                        let peaks = 0.04 * sin(t * 27 + CGFloat(layer)) + CGFloat((i*i+layer) % 7) / 160
                        let y = (0.82 + CGFloat(layer) * 0.08 - slope - peaks) * size.height
                        path.addLine(to: CGPoint(x: t * size.width, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(Color(red: 0.03, green: 0.05, blue: 0.13).opacity(0.56 + Double(layer) * 0.21)))
                }
            }
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}
