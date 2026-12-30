import SwiftUI
import WatchKit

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
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("lumaris.settings.reduceMotion") private var reduceMotion = false

    var body: some View {
        Group {
            if auth.isAuthenticated {
                WatchHomeView()
            } else {
                WatchLoginView()
            }
        }
        .transaction { transaction in
            if systemReduceMotion || reduceMotion { transaction.disablesAnimations = true }
        }
    }
}
