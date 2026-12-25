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