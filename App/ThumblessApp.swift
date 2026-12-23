import SwiftUI

@main
struct ThumblessApp: App {
    @StateObject private var session = SessionManager.shared

    var body: some Scene {
        WindowGroup { ContentView().environmentObject(session) }
    }
}
