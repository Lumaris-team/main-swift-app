import AppKit
import SwiftUI
import WebKit

struct LumaQuizInviteView: View {
    @Environment(\.dismiss) private var dismiss
    let invite: LumaQuizInvite

    var body: some View {
        NavigationStack {
            LumaQuizBrowser(url: invite.url)
                .navigationTitle("LumaQuiz")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 760, minHeight: 560)
    }
}

private struct LumaQuizBrowser: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        WKWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard webView.url != url else { return }
        webView.load(URLRequest(url: url))
    }
}

/// « Rejoindre un LumaQuiz » — reste dans l'app : la page /lumaquiz du site
/// est présentée en WebView, comme pour les deep-links d'invitation.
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