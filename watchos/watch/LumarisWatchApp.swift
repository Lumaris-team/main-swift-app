import SwiftUI

@main
struct LumarisWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(auth)
        }
    }
}

struct WatchRootView: View {
    @EnvironmentObject var auth: AuthManager

    var body: some View {
        Group {
            if auth.isAuthenticated {
                WatchHomeView()
            } else {
                WatchLoginView()
            }
        }
    }
}
