import Foundation

struct LumaQuizInvite: Identifiable {
    let url: URL

    var id: String { url.absoluteString }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "lumaris.fr.eu.org",
              url.path == "/lumaquiz",
              url.user == nil,
              url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        if let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value,
           code.range(of: #"^\d{6}$"#, options: .regularExpression) == nil {
            return nil
        }
        self.url = url
    }
}