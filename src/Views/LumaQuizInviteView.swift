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