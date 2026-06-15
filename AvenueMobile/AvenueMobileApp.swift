import SwiftUI

@main
struct AvenueMobileApp: App {
    // Single source of truth for session state
    @AppStorage("login_type") private var loginType: String = ""

    var body: some Scene {
        WindowGroup {
            Group {
                if loginType.trimmingCharacters(in: .whitespaces).isEmpty {
                    LoginPage()        // Not logged in
                } else {
                    HomeScreen()       // Logged in
                }
            }
        }
    }
}
