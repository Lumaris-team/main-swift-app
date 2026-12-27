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

    func makeUIView(context: Context) -> WKWebView {
        WKWebView()
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard webView.url != url else { return }
        webView.load(URLRequest(url: url))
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