import SwiftUI
import UIKit
import WebKit

struct LumaQuizInviteView: View {
    @Environment(\.dismiss) private var dismiss
    let invite: LumaQuizInvite

    var body: some View {
        NavigationStack {
            LumaQuizBrowser(url: invite.url)
                .navigationTitle("LumaQuiz")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct LumaQuizBrowser: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "lumarisHaptics")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController
        return WKWebView(frame: .zero, configuration: configuration)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard webView.url != url else { return }
        webView.load(URLRequest(url: url))
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "lumarisHaptics")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            let host = message.frameInfo.securityOrigin.host.lowercased()
            let isSiteHost = URL(string: Config.siteBase)?.host?.lowercased() == host
            let isAccountQuizWorker = host.range(
                of: #"^lumaquiz-client-worker\.[a-z0-9_-]+-cloudflare-account\.workers\.dev$"#,
                options: .regularExpression
            ) != nil
            guard let event = message.body as? String,
                  ["quizCompleted", "answerCorrect", "answerIncorrect"].contains(event),
                  message.name == "lumarisHaptics",
                  (isSiteHost || isAccountQuizWorker) else { return }
            Task { @MainActor in
                switch event {
                case "quizCompleted": LumarisHaptics.activityCompleted()
                case "answerCorrect": LumarisHaptics.answerResult(correct: true)
                case "answerIncorrect": LumarisHaptics.answerResult(correct: false)
                default: break
                }
            }
        }
    }
}

/// « Rejoindre un LumaQuiz » — reste dans l'app : la page /lumaquiz du site
/// (pseudo + code, ouverte sans compte) est présentée en WebView, comme pour
/// les deep-links d'invitation. Sans ça, Link() ouvrirait Safari.
struct LumaQuizJoinButton<Label: View>: View {
    private let label: () -> Label
    @State private var invite: LumaQuizInvite?

    init(@ViewBuilder label: @escaping () -> Label) { self.label = label }

    var body: some View {
        Button {
            invite = LumaQuizInvite(url: URL(string: Config.siteBase + "/lumaquiz")!)
        } label: { label() }
        .buttonStyle(.plain)
        .sheet(item: $invite) { LumaQuizInviteView(invite: $0) }
    }
}
