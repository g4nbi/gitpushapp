import SwiftUI

@main
struct GitPushApp: App {
    @StateObject private var auth = AuthStore()

    init() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("GitPushUploads")
        try? FileManager.default.removeItem(at: tmp)
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(auth)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        if auth.token != nil {
            ReposView()
        } else {
            LoginView()
        }
    }
}
